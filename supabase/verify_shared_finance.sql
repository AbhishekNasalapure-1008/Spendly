-- FACULTY EXPLANATION:
-- "I compare the deployed catalog with expected definitions without reading the students’
-- financial records."
-- Stage 4 deployment review for 09b61eee415a4f1e7ef2fa2050274cdddd065351.
-- SQL Editor: run the whole file as postgres. No client identities, receipt objects or financial rows are read.
-- A REVIEW can reflect PostgreSQL deparser/version differences. Inspect actual_definition before interpreting drift.
begin transaction read only;
set local search_path=pg_catalog;
with tabs as (
 select c.*,n.nspname as ns,n.nspname||'.'||c.relname as label from pg_class c join pg_namespace n on n.oid=c.relnamespace
 where (n.nspname='public' and c.relname in ('shared_activity','shared_expenses','shared_expense_splits','shared_payments','shared_contributions'))
 or (n.nspname='spendly_private' and c.relname='ledger_versions')
), routines as (
 select p.*,n.nspname as ns from pg_proc p join pg_namespace n on n.oid=p.pronamespace
 where (n.nspname='public' and p.proname in ('record_shared_contribution','request_shared_payment','decide_shared_payment','submit_shared_expense','review_shared_expense','shared_balances','shared_finance_snapshot'))
 or (n.nspname='spendly_private' and p.proname in ('actor_id','is_member','balance','lock_ledger','log_finance'))
), actual(kind,item,definition) as (
 select 'table',label,concat_ws('|',relkind,relrowsecurity,pg_get_userbyid(relowner)) from tabs
 union all select 'column',label||'.'||a.attname,concat_ws('|',format_type(a.atttypid,a.atttypmod),a.attnotnull,a.attidentity,pg_get_expr(d.adbin,d.adrelid))
 from tabs t join pg_attribute a on a.attrelid=t.oid left join pg_attrdef d on d.adrelid=t.oid and d.adnum=a.attnum where a.attnum>0 and not a.attisdropped
 union all select 'constraint',label||'.'||k.conname,concat_ws('|',k.convalidated,pg_get_constraintdef(k.oid)) from tabs t join pg_constraint k on k.conrelid=t.oid where k.contype in ('p','f','u','c')
 union all select 'index',label||'.'||idx.relname,concat_ws('|',i.indisvalid,i.indisready,pg_get_indexdef(i.indexrelid)) from tabs t join pg_index i on i.indrelid=t.oid join pg_class idx on idx.oid=i.indexrelid
 union all select 'trigger',label||'.'||g.tgname,concat_ws('|',g.tgenabled,pg_get_triggerdef(g.oid)) from tabs t join pg_trigger g on g.tgrelid=t.oid where not g.tgisinternal
 union all select 'policy',schemaname||'.'||tablename||'.'||policyname,concat_ws('|',cmd,permissive,roles::text,coalesce(qual,''),coalesce(with_check,''))
 from pg_policies where (schemaname||'.'||tablename in (select label from tabs))
 or (schemaname='storage' and tablename='objects' and policyname in ('spendly_read_receipt','spendly_attach_receipt','spendly_receipt_read_boundary','spendly_receipt_insert_boundary','spendly_receipt_update_boundary','spendly_receipt_delete_boundary','spendly_receipt_anon_boundary'))
 union all select 'routine',ns||'.'||proname||'('||oidvectortypes(proargtypes)||')',
 concat_ws('|',pg_get_function_arguments(oid),pg_get_function_result(oid),pg_get_userbyid(proowner),prosecdef,provolatile,proconfig::text,replace(prosrc,chr(13),''),
 has_function_privilege('anon',oid,'execute'),has_function_privilege('authenticated',oid,'execute'),
 exists(select from aclexplode(coalesce(proacl,acldefault('f',proowner))) x where x.grantee=0 and x.privilege_type='EXECUTE')) from routines
 union all select 'client privileges',label||' / '||r,concat_ws('|',
 has_table_privilege(r,t.oid,'SELECT'),has_any_column_privilege(r,t.oid,'SELECT'),
 has_any_column_privilege(r,t.oid,'INSERT'),has_any_column_privilege(r,t.oid,'UPDATE'),
 has_table_privilege(r,t.oid,'DELETE'),has_table_privilege(r,t.oid,'TRUNCATE'),
 has_table_privilege(r,t.oid,'TRIGGER'),has_any_column_privilege(r,t.oid,'REFERENCES'))
 from tabs t cross join (values ('anon'::name),('authenticated'::name)) roles(r)
 union all select 'bucket','shared-trip-receipts',concat_ws('|',name,public,file_size_limit,
 array(select unnest(allowed_mime_types) order by 1)::text) from storage.buckets where id='shared-trip-receipts'
 union all select 'storage','objects RLS',relrowsecurity::text from pg_class where oid=to_regclass('storage.objects')
 union all select 'realtime','supabase_realtime / public.shared_activity',concat_ws('|',p.pubinsert,t.rowfilter is null,
 (select array_agg(x order by x) from unnest(t.attnames) x)::text) from pg_publication p join pg_publication_tables t on p.pubname=t.pubname
 where p.pubname='supabase_realtime' and t.schemaname='public' and t.tablename='shared_activity'
), expected(kind,item,fingerprint) as (values
  ('bucket','shared-trip-receipts','d4edef056dc732240cd7c75d8648f144'),
  ('client privileges','public.shared_activity / anon','af2764ca38e04c4c63e2d327554353f4'),
  ('client privileges','public.shared_activity / authenticated','4b5ad866ce6de2608eee2c24133051a9'),
  ('client privileges','public.shared_contributions / anon','af2764ca38e04c4c63e2d327554353f4'),
  ('client privileges','public.shared_contributions / authenticated','4b5ad866ce6de2608eee2c24133051a9'),
  ('client privileges','public.shared_expense_splits / anon','af2764ca38e04c4c63e2d327554353f4'),
  ('client privileges','public.shared_expense_splits / authenticated','4b5ad866ce6de2608eee2c24133051a9'),
  ('client privileges','public.shared_expenses / anon','af2764ca38e04c4c63e2d327554353f4'),
  ('client privileges','public.shared_expenses / authenticated','4b5ad866ce6de2608eee2c24133051a9'),
  ('client privileges','public.shared_payments / anon','af2764ca38e04c4c63e2d327554353f4'),
  ('client privileges','public.shared_payments / authenticated','4b5ad866ce6de2608eee2c24133051a9'),
  ('client privileges','spendly_private.ledger_versions / anon','af2764ca38e04c4c63e2d327554353f4'),
  ('client privileges','spendly_private.ledger_versions / authenticated','af2764ca38e04c4c63e2d327554353f4'),
  ('column','public.shared_activity.actor_id','0da7ef2f17201037f3ed375687b3730e'),
  ('column','public.shared_activity.created_at','99ef8216de48d72f5bd1ae52d7dbe19a'),
  ('column','public.shared_activity.event','79fb781ac266435d1e397ad44de4c65d'),
  ('column','public.shared_activity.id','82e04317ff155e1ccaaf2a79eaf93e69'),
  ('column','public.shared_activity.record_id','0da7ef2f17201037f3ed375687b3730e'),
  ('column','public.shared_activity.trip_id','0da7ef2f17201037f3ed375687b3730e'),
  ('column','public.shared_contributions.amount_paise','71fcee2da3841c1b40db2fa93f89adbd'),
  ('column','public.shared_contributions.created_at','34b00ec7cdbbf151ade09751a38776a6'),
  ('column','public.shared_contributions.id','0da7ef2f17201037f3ed375687b3730e'),
  ('column','public.shared_contributions.member_id','0da7ef2f17201037f3ed375687b3730e'),
  ('column','public.shared_contributions.notes','79fb781ac266435d1e397ad44de4c65d'),
  ('column','public.shared_contributions.paid_on','9386c5953a4d5b774e37eb7681e5cd2e'),
  ('column','public.shared_contributions.recorded_by','0da7ef2f17201037f3ed375687b3730e'),
  ('column','public.shared_contributions.trip_id','0da7ef2f17201037f3ed375687b3730e'),
  ('column','public.shared_expense_splits.amount_paise','71fcee2da3841c1b40db2fa93f89adbd'),
  ('column','public.shared_expense_splits.expense_id','0da7ef2f17201037f3ed375687b3730e'),
  ('column','public.shared_expense_splits.participant_id','0da7ef2f17201037f3ed375687b3730e'),
  ('column','public.shared_expense_splits.trip_id','0da7ef2f17201037f3ed375687b3730e'),
  ('column','public.shared_expenses.amount_paise','71fcee2da3841c1b40db2fa93f89adbd'),
  ('column','public.shared_expenses.category','79fb781ac266435d1e397ad44de4c65d'),
  ('column','public.shared_expenses.created_at','34b00ec7cdbbf151ade09751a38776a6'),
  ('column','public.shared_expenses.expense_date','9386c5953a4d5b774e37eb7681e5cd2e'),
  ('column','public.shared_expenses.funding_source','79fb781ac266435d1e397ad44de4c65d'),
  ('column','public.shared_expenses.id','8f8f0fb5b68f22730d85c813a9c95d7c'),
  ('column','public.shared_expenses.notes','5337fd5f27f35b68f86db904723c44b9'),
  ('column','public.shared_expenses.payer_id','0da7ef2f17201037f3ed375687b3730e'),
  ('column','public.shared_expenses.request_id','0da7ef2f17201037f3ed375687b3730e'),
  ('column','public.shared_expenses.review_reason','acd9d947670e3f99fcdc3bb264af6749'),
  ('column','public.shared_expenses.reviewed_at','5c6948c2eaaa34c57eb39ff12fa8f5e6'),
  ('column','public.shared_expenses.reviewed_by','d0766537d3a743ce5321560765b96dd9'),
  ('column','public.shared_expenses.status','05ba63d3729befc2394f517262262ff9'),
  ('column','public.shared_expenses.submitted_by','0da7ef2f17201037f3ed375687b3730e'),
  ('column','public.shared_expenses.title','79fb781ac266435d1e397ad44de4c65d'),
  ('column','public.shared_expenses.trip_id','0da7ef2f17201037f3ed375687b3730e'),
  ('column','public.shared_payments.amount_paise','71fcee2da3841c1b40db2fa93f89adbd'),
  ('column','public.shared_payments.created_at','34b00ec7cdbbf151ade09751a38776a6'),
  ('column','public.shared_payments.decided_at','5c6948c2eaaa34c57eb39ff12fa8f5e6'),
  ('column','public.shared_payments.decided_by','d0766537d3a743ce5321560765b96dd9'),
  ('column','public.shared_payments.id','0da7ef2f17201037f3ed375687b3730e'),
  ('column','public.shared_payments.payer_id','d0766537d3a743ce5321560765b96dd9'),
  ('column','public.shared_payments.recipient_id','0da7ef2f17201037f3ed375687b3730e'),
  ('column','public.shared_payments.requested_by','0da7ef2f17201037f3ed375687b3730e'),
  ('column','public.shared_payments.status','05ba63d3729befc2394f517262262ff9'),
  ('column','public.shared_payments.trip_id','0da7ef2f17201037f3ed375687b3730e'),
  ('column','spendly_private.ledger_versions.revision','71fcee2da3841c1b40db2fa93f89adbd'),
  ('column','spendly_private.ledger_versions.trip_id','0da7ef2f17201037f3ed375687b3730e'),
  ('constraint','public.shared_activity.shared_activity_actor_id_fkey','e710d4d3ad795408c2928de3e3f2ecb3'),
  ('constraint','public.shared_activity.shared_activity_pkey','349ea10f91e10eb40ecf721a172a7920'),
  ('constraint','public.shared_activity.shared_activity_trip_id_fkey','6f3bb374bbddb0d0afbf3afa02fcd319'),
  ('constraint','public.shared_contributions.shared_contributions_amount_paise_check','c534c2cacc4e467c035bc6143edec562'),
  ('constraint','public.shared_contributions.shared_contributions_notes_check','2147ffa3d64ee6587e7413ed1c304f15'),
  ('constraint','public.shared_contributions.shared_contributions_pkey','349ea10f91e10eb40ecf721a172a7920'),
  ('constraint','public.shared_contributions.shared_contributions_trip_id_member_id_fkey','6d5569d078aae4d7df63be2dfab3f0b9'),
  ('constraint','public.shared_contributions.shared_contributions_trip_id_recorded_by_fkey','1ff82afd0fa65a9de623acea5dd20c64'),
  ('constraint','public.shared_expense_splits.shared_expense_splits_amount_paise_check','707348aa1bbce502a9ed4d1ca09df7f5'),
  ('constraint','public.shared_expense_splits.shared_expense_splits_pkey','122b11386dcf21d3e66d3cafe234a07f'),
  ('constraint','public.shared_expense_splits.shared_expense_splits_trip_id_expense_id_fkey','5bc562b8aba04d5d87a8e41a9dec5f13'),
  ('constraint','public.shared_expense_splits.shared_expense_splits_trip_id_participant_id_fkey','2fa5066abf3688dc178bffa5a4592c54'),
  ('constraint','public.shared_expenses.shared_expenses_amount_paise_check','c534c2cacc4e467c035bc6143edec562'),
  ('constraint','public.shared_expenses.shared_expenses_category_check','deab50e0b7f4c5ba468130e11f216edd'),
  ('constraint','public.shared_expenses.shared_expenses_funding_source_check','b8d42adcaafa35538a2c42bcac878919'),
  ('constraint','public.shared_expenses.shared_expenses_notes_check','2147ffa3d64ee6587e7413ed1c304f15'),
  ('constraint','public.shared_expenses.shared_expenses_pkey','349ea10f91e10eb40ecf721a172a7920'),
  ('constraint','public.shared_expenses.shared_expenses_status_check','4c62b40c25e99623b3eb79d6c128c70e'),
  ('constraint','public.shared_expenses.shared_expenses_submitted_by_request_id_key','6455ec3489a0013789a917feb144e6be'),
  ('constraint','public.shared_expenses.shared_expenses_title_check','640b55467a2d8b85576378233c45bfe9'),
  ('constraint','public.shared_expenses.shared_expenses_trip_id_fkey','6f3bb374bbddb0d0afbf3afa02fcd319'),
  ('constraint','public.shared_expenses.shared_expenses_trip_id_id_key','24859a182851c41361d7ab592008b375'),
  ('constraint','public.shared_expenses.shared_expenses_trip_id_payer_id_fkey','2f97b584910ceefab08ea62ede118a08'),
  ('constraint','public.shared_expenses.shared_expenses_trip_id_reviewed_by_fkey','0c1ef0f921ddbb6b56f756f4afbbe515'),
  ('constraint','public.shared_expenses.shared_expenses_trip_id_submitted_by_fkey','a4c119c5c49d3b30aff24bef239525ff'),
  ('constraint','public.shared_payments.shared_payments_amount_paise_check','c534c2cacc4e467c035bc6143edec562'),
  ('constraint','public.shared_payments.shared_payments_check','ecae5a106d4265a065535e5d8da35201'),
  ('constraint','public.shared_payments.shared_payments_check1','cc31cb8200449b12dcc16ba87eb9de26'),
  ('constraint','public.shared_payments.shared_payments_pkey','349ea10f91e10eb40ecf721a172a7920'),
  ('constraint','public.shared_payments.shared_payments_status_check','1b916c7e93e309f1d9a89f46622dc36d'),
  ('constraint','public.shared_payments.shared_payments_trip_id_decided_by_fkey','8b02f1b52965e5779cc0857579095f36'),
  ('constraint','public.shared_payments.shared_payments_trip_id_payer_id_fkey','2f97b584910ceefab08ea62ede118a08'),
  ('constraint','public.shared_payments.shared_payments_trip_id_recipient_id_fkey','cebc136d85f0a30fdf253a9975d93e48'),
  ('constraint','public.shared_payments.shared_payments_trip_id_requested_by_fkey','d313926eb8abe8e7787ed1d962c86b3b'),
  ('constraint','spendly_private.ledger_versions.ledger_versions_pkey','08e0c6858532de1ac942d4862526ec46'),
  ('constraint','spendly_private.ledger_versions.ledger_versions_trip_id_fkey','6f3bb374bbddb0d0afbf3afa02fcd319'),
  ('index','public.shared_activity.shared_activity_by_trip','ac0ab373ca0193b81e21e15da01f9040'),
  ('index','public.shared_activity.shared_activity_pkey','9566f3d271f0f0ad6a8b25e2d088be79'),
  ('index','public.shared_contributions.shared_contributions_by_trip','0e70680fa75ad8ec8960fbacae014053'),
  ('index','public.shared_contributions.shared_contributions_pkey','2a101698d4c6e0d04f169d30bccebb6e'),
  ('index','public.shared_expense_splits.shared_expense_splits_pkey','3edcb3a4a7eb0d696876ac667c985110'),
  ('index','public.shared_expenses.shared_expenses_by_status','2c17be83cd85a2f37182c5a396020536'),
  ('index','public.shared_expenses.shared_expenses_pkey','bf33a5b0839f35e37a6b7d92cce9ca6a'),
  ('index','public.shared_expenses.shared_expenses_submitted_by_request_id_key','2a5851cbfd67f9c54aa9d2510b949e9c'),
  ('index','public.shared_expenses.shared_expenses_trip_id_id_key','36839aa3f2e29c50f8e2c626abae48d6'),
  ('index','public.shared_payments.shared_payments_by_trip','fe33485cc70021dcd502f7bf0726cf6f'),
  ('index','public.shared_payments.shared_payments_pkey','3c0d96b0e098798b614bfab2ba5279d1'),
  ('index','spendly_private.ledger_versions.ledger_versions_pkey','4060d6641ea4864dfe3a96bf6aecd050'),
  ('policy','public.shared_activity.read_shared_activity','8c282f3579657bdc64f30edb665edac1'),
  ('policy','public.shared_contributions.members_read_contributions','8c282f3579657bdc64f30edb665edac1'),
  ('policy','public.shared_expense_splits.shared_split_visibility','f048b1ce1cce5b97427e80bfb0ad18c4'),
  ('policy','public.shared_expenses.shared_expense_visibility','15c4b182d6224825aa9111856506491c'),
  ('policy','public.shared_payments.members_read_payments','8c282f3579657bdc64f30edb665edac1'),
  ('policy','storage.objects.spendly_attach_receipt','40095567b2cc170ac5538d7bd9bbafdd'),
  ('policy','storage.objects.spendly_read_receipt','7bdd1ac36a98b69ce1ac91f9abe94a68'),
  ('policy','storage.objects.spendly_receipt_anon_boundary','cb432a53a1ed734bab4b506c0306beb5'),
  ('policy','storage.objects.spendly_receipt_delete_boundary','223daf4b71fae91a3c29d34b8940ae9c'),
  ('policy','storage.objects.spendly_receipt_insert_boundary','94627e4da038ebb81bf5ca102f07a513'),
  ('policy','storage.objects.spendly_receipt_read_boundary','ba3572bac17088ea59dc45c1eedf7466'),
  ('policy','storage.objects.spendly_receipt_update_boundary','ac171338fd3e14b5abfb5bcc5d31e1e7'),
  ('realtime','supabase_realtime / public.shared_activity','d1e757a04a8513ff7d4ae223310556f1'),
  ('routine','public.decide_shared_payment(uuid, uuid, boolean)','175d18db877dcc3ce56df50ed8a8cee3'),
  ('routine','public.record_shared_contribution(uuid, uuid, uuid, bigint, date, text)','9097ce5c4deb6b53db23ff6d3b08a06d'),
  ('routine','public.request_shared_payment(uuid, uuid, boolean, uuid, bigint)','702d9ad5d9f499176286ecb996562c29'),
  ('routine','public.review_shared_expense(uuid, uuid, boolean, text)','f1c4de1b062e846de2673caf22274c83'),
  ('routine','public.shared_balances(uuid)','ce2eb60fa3c3160d6c0bf8e032dae003'),
  ('routine','public.shared_finance_snapshot(uuid)','a9f5116d548524df7d102942e0cc84bc'),
  ('routine','public.submit_shared_expense(uuid, uuid, text, text, date, bigint, uuid, text, text, jsonb)','bef3c808b0b573b82240e916cd9b9757'),
  ('routine','spendly_private.actor_id()','4b0265a4b52f2f7ce3be405cd1b2c90b'),
  ('routine','spendly_private.balance(uuid, uuid)','23235ea2d81e4035d4f0b5da2d4364b8'),
  ('routine','spendly_private.is_member(uuid)','e9aed50981c8d062f79d63ffa14b6875'),
  ('routine','spendly_private.lock_ledger(uuid)','0507e02e0ea01c5157311a7ed034846a'),
  ('routine','spendly_private.log_finance()','afc45f43be2b132316ae2d09654fd440'),
  ('storage','objects RLS','b326b5062b2f0e69046810717534cb09'),
  ('table','public.shared_activity','9bbb6cb02d64d06a9bdc6631574b8b44'),
  ('table','public.shared_contributions','9bbb6cb02d64d06a9bdc6631574b8b44'),
  ('table','public.shared_expense_splits','9bbb6cb02d64d06a9bdc6631574b8b44'),
  ('table','public.shared_expenses','9bbb6cb02d64d06a9bdc6631574b8b44'),
  ('table','public.shared_payments','9bbb6cb02d64d06a9bdc6631574b8b44'),
  ('table','spendly_private.ledger_versions','9bbb6cb02d64d06a9bdc6631574b8b44'),
  ('trigger','public.shared_contributions.contribution_activity','765f1734e33aa2d8613a753a5c479980'),
  ('trigger','public.shared_expenses.expense_activity','53254b0cbe415516ed1edee6cf0ee928'),
  ('trigger','public.shared_payments.payment_activity','8b6d31870f3a228028bd915e8d144ced')
), results as (
 select coalesce(e.kind,a.kind) kind,coalesce(e.item,a.item) item,
 case when e.item is null then 'UNEXPECTED' when a.item is null then 'MISSING'
 when md5(a.definition)<>e.fingerprint then 'REVIEW' else 'PASS' end status,a.definition
 from expected e full join actual a using(kind,item)
)
select status,kind,item,case when status<>'PASS' then definition end actual_definition from results
union all
select 'INSPECT','other Storage policy',policyname,concat_ws('|',cmd,permissive,roles::text,qual,with_check)
from pg_policies where schemaname='storage' and tablename='objects'
and not exists(select from expected where kind='policy' and item='storage.objects.'||policyname)
order by 1,2,3;
commit;
