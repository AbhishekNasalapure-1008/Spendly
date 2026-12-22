-- FACULTY EXPLANATION:
-- "I check for naming conflicts before deployment so existing database objects are
-- preserved."
-- Read only. Run in the intended project's SQL Editor before either Stage 4 migration.
-- An initial deployment should return zero collisions. Investigate each row before proceeding.
with relations(name) as (values
    ('public.shared_expenses'),
    ('public.shared_expense_splits'),
    ('public.shared_contributions'),
    ('public.shared_payments'),
    ('spendly_private.ledger_versions'),
    ('public.shared_activity'),
    ('public.shared_expenses_by_status'),
    ('public.shared_payments_by_trip'),
    ('public.shared_contributions_by_trip'),
    ('public.shared_activity_by_trip')),
routines(name) as (values
    ('spendly_private.lock_ledger'),
    ('spendly_private.balance'),
    ('public.record_shared_contribution'),
    ('public.request_shared_payment'),
    ('public.decide_shared_payment'),
    ('public.submit_shared_expense'),
    ('public.review_shared_expense'),
    ('public.shared_balances'),
    ('spendly_private.log_finance'),
    ('public.shared_finance_snapshot')),
storage_policies(name) as (values
    ('spendly_read_receipt'),
    ('spendly_attach_receipt'),
    ('spendly_receipt_read_boundary'),
    ('spendly_receipt_insert_boundary'),
    ('spendly_receipt_update_boundary'),
    ('spendly_receipt_delete_boundary'),
    ('spendly_receipt_anon_boundary'))
select 'relation' kind,name from relations where to_regclass(name) is not null
union all select 'routine',r.name from routines r
 join pg_namespace n on n.nspname=split_part(r.name,'.',1)
 join pg_proc p on p.pronamespace=n.oid and p.proname=split_part(r.name,'.',2)
union all select 'storage policy',s.name from storage_policies s
 join pg_policies p on p.schemaname='storage' and p.tablename='objects' and p.policyname=s.name
union all select 'bucket',id from storage.buckets where id='shared-trip-receipts';

-- Verify prerequisites separately from collisions.
select current_user as deployment_role, to_regclass('public.trip_members') as membership,
 to_regprocedure('spendly_private.actor_id()') as identity_helper,
 to_regprocedure('spendly_private.is_member(uuid)') as membership_helper,
 to_regclass('storage.objects') as storage_objects,
 exists(select from pg_publication where pubname='supabase_realtime') as publication_available;
