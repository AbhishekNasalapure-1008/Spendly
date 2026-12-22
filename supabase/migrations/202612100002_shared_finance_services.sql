-- FACULTY EXPLANATION:
-- "I use activity events to tell other devices when to fetch a fresh financial snapshot."
begin;
set local role postgres;
-- Each event links a trip, record and actor to an action in the ledger.
create table public.shared_activity (
 id bigint generated always as identity primary key,
 trip_id uuid not null references public.trips(id),
 record_id uuid not null,
 actor_id uuid not null references public.profiles(id),
 event text not null,
 created_at timestamptz not null default clock_timestamp()
);
create index shared_activity_by_trip on public.shared_activity(trip_id,id desc);
alter table public.shared_activity enable row level security;
revoke all on public.shared_activity from public,anon,authenticated;
grant select on public.shared_activity to authenticated;
-- Keep activity visible only to members of the same trip.
create policy read_shared_activity on public.shared_activity for select to authenticated
 using(spendly_private.is_member(trip_id));
-- The trigger records the authenticated actor and action inside the financial transaction.
create function spendly_private.log_finance() returns trigger
language plpgsql security definer set search_path='' as $$
declare label text;
begin
 case tg_table_name
 when 'shared_expenses' then label:='Expense '||new.status;
 when 'shared_payments' then label:=case when new.payer_id is null then 'Refund ' else 'Payment ' end||new.status;
 when 'shared_contributions' then label:='Contribution received';
 end case;
 insert into public.shared_activity(trip_id,record_id,actor_id,event)
 values(new.trip_id,new.id,spendly_private.actor_id(),label);
 return new;
end $$;
revoke all on function spendly_private.log_finance() from public,anon,authenticated;
-- These triggers automatically log expense decisions, payment changes and deposits.
create trigger expense_activity after insert or update on public.shared_expenses for each row execute function spendly_private.log_finance();
create trigger payment_activity after insert or update on public.shared_payments for each row execute function spendly_private.log_finance();
create trigger contribution_activity after insert on public.shared_contributions for each row execute function spendly_private.log_finance();
-- Publish activity changes so connected clients can request fresh data.
alter publication supabase_realtime add table public.shared_activity;

-- Restrict the private receipt bucket to JPEG and PNG files up to five MiB.
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
 values('shared-trip-receipts','shared-trip-receipts',false,5242880,array['image/jpeg','image/png']);
-- The immutable object name is also its expense foreign reference. No overwrite or client delete.
-- A receipt path must match an expense the caller can read.
create policy spendly_read_receipt on storage.objects for select to authenticated using (
 bucket_id='shared-trip-receipts' and exists(select from public.shared_expenses e
 where name=e.trip_id::text||'/'||e.id::text));
-- Only the original submitter may attach an image while the expense is pending.
create policy spendly_attach_receipt on storage.objects for insert to authenticated with check (
 bucket_id='shared-trip-receipts' and exists(select from public.shared_expenses e
 where name=e.trip_id::text||'/'||e.id::text and e.submitted_by=spendly_private.actor_id() and e.status='pending'));

-- Keep permissive policies for other buckets from opening this bucket.
-- Restrictive conditions also apply when a different Storage policy permits a read.
create policy spendly_receipt_read_boundary on storage.objects as restrictive for select to authenticated
 using (bucket_id <> 'shared-trip-receipts' or exists(select from public.shared_expenses e
 where name=e.trip_id::text||'/'||e.id::text));
-- Apply the pending-submitter check even if another policy allows uploads.
create policy spendly_receipt_insert_boundary on storage.objects as restrictive for insert to authenticated
 with check (bucket_id <> 'shared-trip-receipts' or exists(select from public.shared_expenses e
 where name=e.trip_id::text||'/'||e.id::text and e.submitted_by=spendly_private.actor_id() and e.status='pending'));
-- Protect stored receipts from client overwrites and moves into this bucket.
create policy spendly_receipt_update_boundary on storage.objects as restrictive for update to public
 using(bucket_id <> 'shared-trip-receipts') with check(bucket_id <> 'shared-trip-receipts');
-- Preserve the image associated with the financial record.
create policy spendly_receipt_delete_boundary on storage.objects as restrictive for delete to public
 using(bucket_id <> 'shared-trip-receipts');

-- Keep anonymous Storage requests outside the shared receipt bucket.
create policy spendly_receipt_anon_boundary on storage.objects as restrictive for all to anon
 using(bucket_id <> 'shared-trip-receipts') with check(bucket_id <> 'shared-trip-receipts');

-- One PostgREST request reads all sections against the same statement snapshot.
-- Assemble a single dashboard response under the caller’s row access rules.
create function public.shared_finance_snapshot(p_trip uuid) returns jsonb
language sql stable security invoker set search_path='' as $$
 select jsonb_build_object(
 'expenses',coalesce((select jsonb_agg(to_jsonb(e)||jsonb_build_object('splits',
 (select jsonb_object_agg(s.participant_id,s.amount_paise) from public.shared_expense_splits s where s.expense_id=e.id),
 'receipt',exists(select from storage.objects o where o.bucket_id='shared-trip-receipts' and o.name=e.trip_id::text||'/'||e.id::text))
 order by e.created_at desc,e.id) from public.shared_expenses e where e.trip_id=p_trip),'[]'),
 'contributions',coalesce((select jsonb_agg(c order by c.created_at desc,c.id) from public.shared_contributions c where c.trip_id=p_trip),'[]'),
 'payments',coalesce((select jsonb_agg(p order by p.created_at desc,p.id) from public.shared_payments p where p.trip_id=p_trip),'[]'),
 'balances',(select jsonb_agg(b) from public.shared_balances(p_trip) b),
 'activity',coalesce((select jsonb_agg(a order by a.id desc) from public.shared_activity a where a.trip_id=p_trip),'[]'))
$$;
revoke all on function public.shared_finance_snapshot(uuid) from public,anon,authenticated;
grant execute on function public.shared_finance_snapshot(uuid) to authenticated;
commit;
