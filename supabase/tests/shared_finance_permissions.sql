-- FACULTY EXPLANATION:
-- "These disposable fixtures check rejected allocations, receipt visibility and denied
-- financial operations."
begin;
set local plpgsql.check_asserts=on;
do $$
declare a uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); x uuid:=gen_random_uuid();
  t uuid; e uuid; code text; request uuid:=gen_random_uuid(); body jsonb;
begin
  insert into auth.users(id) values(a),(b),(x);
  set local role authenticated;
  perform set_config('request.jwt.claim.sub',a::text,true);
  perform set_config('request.jwt.claims',jsonb_build_object('sub',a,'is_anonymous',false)::text,true);
  t:=public.create_shared_trip('Finance permissions','','A');
  code:=public.issue_trip_invite(t);
  perform set_config('request.jwt.claim.sub',b::text,true);
  perform set_config('request.jwt.claims',jsonb_build_object('sub',b,'is_anonymous',false)::text,true);
  perform public.join_shared_trip(code,'B');
  begin
    perform public.submit_shared_expense(t,request,'Food','Meals',current_date,200,b,'personal','',jsonb_build_object(b,199));
    raise exception 'Invalid split accepted';
  exception when raise_exception then if sqlerrm<>'Allocations must total the expense' then raise; end if; end;
  begin
    perform public.submit_shared_expense(t,request,'Food','Meals',current_date,200,b,'personal','',jsonb_build_object(x,200));
    raise exception 'Invalid participant accepted';
  exception when foreign_key_violation then null; end;
  e:=public.submit_shared_expense(t,request,'Food','Meals',current_date,200,b,'personal','',jsonb_build_object(b,200));
  assert e=public.submit_shared_expense(t,request,'Food','Meals',current_date,200,b,'personal','',jsonb_build_object(b,200));
  insert into storage.objects(bucket_id,name) values('shared-trip-receipts',t::text||'/'||e::text);
  body:=public.shared_finance_snapshot(t);
  assert body->'expenses'->0->>'receipt'='true';
  assert jsonb_array_length(body->'activity')=1;
  perform set_config('request.jwt.claim.sub',x::text,true);
  perform set_config('request.jwt.claims',jsonb_build_object('sub',x,'is_anonymous',false)::text,true);
  assert not exists(select from storage.objects where bucket_id='shared-trip-receipts');
  assert not exists(select from public.shared_activity where trip_id=t);
  begin perform public.shared_finance_snapshot(t);raise exception 'Outsider read balances';
  exception when insufficient_privilege then null;end;
  perform set_config('request.jwt.claim.sub',a::text,true);
  perform set_config('request.jwt.claims',jsonb_build_object('sub',a,'is_anonymous',false)::text,true);
  perform public.review_shared_expense(t,e,false,'Duplicate receipt');
  begin perform public.review_shared_expense(t,e,true,'');raise exception 'Review overwritten';
  exception when raise_exception then if sqlerrm<>'Expense already reviewed' then raise;end if;end;
  assert not exists(select from public.shared_balances(t) where net_paise<>'0');
  perform set_config('request.jwt.claims',jsonb_build_object('sub',a,'is_anonymous',true)::text,true);
  begin perform public.record_shared_contribution(t,request,a,100,current_date,'');raise exception 'Anonymous wrote';
  exception when insufficient_privilege then null;end;
end $$;
rollback;
