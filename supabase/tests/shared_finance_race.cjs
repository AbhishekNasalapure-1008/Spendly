// Run with pg available in NODE_PATH against a new, empty, disposable cluster.
// Requires a loopback port and a random test password supplied by the launcher.
const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');
const { readFileSync, readdirSync } = require('node:fs');
const { Client } = require('pg');
const { join } = require('node:path');
async function run() {
  if (!process.env.SPENDLY_TEST_PORT || !process.env.SPENDLY_TEST_PASSWORD) throw Error('Missing disposable database settings');
  const config = {host:'127.0.0.1', port:Number(process.env.SPENDLY_TEST_PORT),
    user:'postgres',password:process.env.SPENDLY_TEST_PASSWORD,database:'postgres'};
  const admin = new Client(config), first = new Client(config), second = new Client(config);
  await admin.connect();
  try {
    await admin.query(`create role anon;create role authenticated;create schema auth;
      create table auth.users(id uuid primary key);
      create function auth.jwt() returns jsonb language sql as $$select current_setting('request.jwt.claims',true)::jsonb$$;
      create function auth.uid() returns uuid language sql as $$select (auth.jwt()->>'sub')::uuid$$;
      grant usage on schema auth to authenticated;
      create schema storage;create table storage.buckets(id text primary key,name text,public boolean,file_size_limit bigint,allowed_mime_types text[]);
      create table storage.objects(bucket_id text,name text,primary key(bucket_id,name));alter table storage.objects enable row level security;
      grant usage on schema storage to authenticated;grant select,insert on storage.objects to authenticated;
      create publication supabase_realtime;`);
    for(const dir of ['migrations','tests']) {
      const path=join(__dirname,'..',dir);
      for(const file of readdirSync(path).filter(f=>f.endsWith('.sql')).sort()){
        if(file==='202612100001_shared_finance.sql'){
          const preflight=await admin.query(readFileSync(join(__dirname,'..','preflight_shared_finance.sql'),'utf8'));
          assert.equal(preflight[0].rowCount,0);
          assert.equal(preflight[1].rows[0].publication_available,true);
        }
        await admin.query(readFileSync(join(path,file),'utf8'));
        console.log('PASS',file);
      }
    }
    const a=randomUUID(), b=randomUUID(), c=randomUUID();
    const identify=(db,id)=>db.query("select set_config('request.jwt.claims',$1,false)",[JSON.stringify({sub:id,is_anonymous:false})]);
    await admin.query('insert into auth.users values($1),($2),($3)',[a,b,c]);
    await admin.query('set role authenticated');
    await identify(admin,a);
    const scalar=async(db,sql,args)=>(await db.query(sql,args)).rows[0].v;
    const trip=await scalar(admin,"select public.create_shared_trip('QA','','A') v");
    const code=await scalar(admin,'select public.issue_trip_invite($1) v',[trip]);
    await admin.query("select public.record_shared_contribution($1,$2,$3,900,current_date,'')",[trip,randomUUID(),a]);
    await Promise.all([first.connect(),second.connect()]);
    for(const [db,id] of [[first,b],[second,c]]){
      await db.query('set role authenticated');await identify(db,id);
      await db.query("select public.join_shared_trip($1,'Reviewer')",[code]);
    }
    const request=randomUUID(), other=randomUUID();
    const make=(id)=>admin.query('select public.request_shared_payment($1,$2,true,$3,900)',[trip,id,a]);
    // Two devices logged into the treasurer account retry the same request.
    await identify(first,a);
    await Promise.all([make(request),first.query('select public.request_shared_payment($1,$2,true,$3,900)',[trip,request,a])]);
    await identify(first,b);
    assert.equal(await scalar(admin,"select count(*)::int v from public.shared_activity where event='Refund pending'"),1);
    await make(other);
    await first.query('begin');
    await first.query('select public.decide_shared_payment($1,$2,true)',[trip,request]);
    const pid=second.processID;
    const contender=second.query('select public.decide_shared_payment($1,$2,true)',[trip,other])
      .then(()=>null,e=>e.message);
    await admin.query('reset role');
    let blocked=false;
    for(let i=0;i<100 && !blocked;i++){
      blocked=await scalar(admin,'select cardinality(pg_blocking_pids($1))>0 v',[pid]);
      if(!blocked)await new Promise(r=>setTimeout(r,20));
    }
    assert.ok(blocked,'overlap must block on first transaction');
    await first.query('commit');
    assert.equal(await contender,'Balance has changed');
    await first.query('select public.decide_shared_payment($1,$2,true)',[trip,request]);
    assert.equal(await scalar(admin,"select count(*)::int v from public.shared_activity where event='Refund confirmed'"),1);
    assert.equal(await scalar(first,'select count(*)::int v from public.shared_balances($1) where net_paise<>\'0\'',[trip]),0);
    console.log('PASS overlapping confirmations, single audit effect and balanced ledger');
  } finally {await Promise.allSettled([first.end(),second.end(),admin.end()]);}
}
run().catch(e=>{console.error(e.message);process.exitCode=1;});
