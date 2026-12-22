-- FACULTY EXPLANATION:
-- "I keep financial decisions in PostgreSQL so every device uses the same permissions and
-- balances."
begin;
set local role postgres;

-- A submission starts pending. Trip-scoped keys check the payer and submitter, while the
-- request ID protects retries.
create table public.shared_expenses (
  id uuid primary key default gen_random_uuid(),
  trip_id uuid not null references public.trips(id),
  submitted_by uuid not null,
  payer_id uuid not null,
  request_id uuid not null,
  title text not null check (length(trim(title)) between 1 and 120),
  category text not null check (length(trim(category)) between 1 and 80),
  expense_date date not null,
  amount_paise bigint not null check (amount_paise between 1 and 9007199254740991),
  funding_source text not null check (funding_source in ('personal', 'pool')),
  notes text not null default '' check (length(notes) <= 2000),
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected')),
  created_at timestamptz not null default now(),
  unique (trip_id, id),
  unique (submitted_by, request_id),
  foreign key (trip_id, submitted_by) references public.trip_members(trip_id, user_id),
  foreign key (trip_id, payer_id) references public.trip_members(trip_id, user_id)
);

-- Store one paise amount per participant. Both the expense and the member must belong to
-- this trip.
create table public.shared_expense_splits (
  trip_id uuid not null,
  expense_id uuid not null,
  participant_id uuid not null,
  amount_paise bigint not null check (amount_paise between 0 and 9007199254740991),
  primary key (expense_id, participant_id),
  foreign key (trip_id, expense_id) references public.shared_expenses(trip_id, id),
  foreign key (trip_id, participant_id) references public.trip_members(trip_id, user_id)
);

create index shared_expenses_by_status on public.shared_expenses(trip_id, status, expense_date);
alter table public.shared_expenses enable row level security;
alter table public.shared_expense_splits enable row level security;
revoke all on public.shared_expenses, public.shared_expense_splits from public, anon, authenticated;
grant select on public.shared_expenses, public.shared_expense_splits to authenticated;

-- Approved purchases are visible to members. Other decisions are limited to the submitter
-- and treasurer.
create policy shared_expense_visibility on public.shared_expenses for select to authenticated
  using (spendly_private.is_member(trip_id) and
    (status = 'approved' or submitted_by = spendly_private.actor_id()
     or exists (select 1 from public.trips t where t.id = shared_expenses.trip_id
                and t.treasurer_id = spendly_private.actor_id())));
-- A participant share follows the viewing rights of its parent expense.
create policy shared_split_visibility on public.shared_expense_splits for select to authenticated
  using (exists (select 1 from public.shared_expenses e where e.id = expense_id));


-- Record the contributor separately from the treasurer who received the cash.
create table public.shared_contributions (
  id uuid primary key,
  trip_id uuid not null,
  member_id uuid not null,
  recorded_by uuid not null,
  amount_paise bigint not null check(amount_paise between 1 and 9007199254740991),
  paid_on date not null,
  notes text not null check(length(notes)<=2000),
  created_at timestamptz not null default now(),
  foreign key(trip_id,member_id) references public.trip_members(trip_id,user_id),
  foreign key(trip_id,recorded_by) references public.trip_members(trip_id,user_id)
);
-- A null payer means a pool refund. A final decision needs a timestamp and an independent
-- reviewer.
create table public.shared_payments (
  id uuid primary key,
  trip_id uuid not null,
  payer_id uuid,
  recipient_id uuid not null,
  requested_by uuid not null,
  amount_paise bigint not null check(amount_paise between 1 and 9007199254740991),
  created_at timestamptz not null default now(),
  status text not null default 'pending' check(status in ('pending','confirmed','rejected')),
  decided_by uuid,
  decided_at timestamptz,
  check(payer_id is distinct from recipient_id),
  check((status='pending' and decided_by is null and decided_at is null)
     or (status<>'pending' and decided_by is not null and decided_at is not null and decided_by<>requested_by)),
  foreign key(trip_id,payer_id) references public.trip_members(trip_id,user_id),
  foreign key(trip_id,recipient_id) references public.trip_members(trip_id,user_id),
  foreign key(trip_id,requested_by) references public.trip_members(trip_id,user_id),
  foreign key(trip_id,decided_by) references public.trip_members(trip_id,user_id)
);
-- Link the expense reviewer to the same trip as the submission.
alter table public.shared_expenses add column reviewed_by uuid,
  add column reviewed_at timestamptz, add column review_reason text,
  add foreign key(trip_id,reviewed_by) references public.trip_members(trip_id,user_id);
create index shared_payments_by_trip on public.shared_payments(trip_id,status);
create index shared_contributions_by_trip on public.shared_contributions(trip_id,member_id);
alter table public.shared_payments enable row level security;
alter table public.shared_contributions enable row level security;
revoke all on public.shared_payments,public.shared_contributions from public,anon,authenticated;
grant select on public.shared_payments,public.shared_contributions to authenticated;
-- Only members can read the trip’s payment history.
create policy members_read_payments on public.shared_payments for select to authenticated using(spendly_private.is_member(trip_id));
-- Apply the same membership requirement to deposits.
create policy members_read_contributions on public.shared_contributions for select to authenticated using(spendly_private.is_member(trip_id));

-- Every financial writer takes this lock before reading or changing balances.
-- Keep a private revision per trip so competing financial writes can detect stale
-- transactions.
create table spendly_private.ledger_versions (
  trip_id uuid primary key references public.trips(id),
  revision bigint not null
);
revoke all on spendly_private.ledger_versions from public,anon,authenticated;
alter table spendly_private.ledger_versions enable row level security;

-- Verify membership and lock this trip before changing money. Return its treasurer for
-- role checks.
create function spendly_private.lock_ledger(p_trip uuid) returns uuid
language plpgsql set search_path='' as $$
declare keeper uuid;
begin
  if not spendly_private.is_member(p_trip) then raise insufficient_privilege; end if;
  select treasurer_id into strict keeper from public.trips where id=p_trip for update;
  -- Updating the revision also forces stale repeatable-read writers to abort.
  insert into spendly_private.ledger_versions(trip_id,revision) values(p_trip,1)
    on conflict(trip_id) do update set revision=spendly_private.ledger_versions.revision+1;
  return keeper;
end $$;

-- Positive balance is a claim. A null account represents the pool as debtor.
-- Return a member’s net claim or the pool’s signed balance. Only approved expenses and
-- confirmed transfers count.
create function spendly_private.balance(p_trip uuid,p_user uuid) returns numeric
language sql stable set search_path='' as $$
  select coalesce(sum(delta),0) from (
    select case when p_user is null then -amount_paise else amount_paise end delta
      from public.shared_contributions where trip_id=p_trip and (member_id=p_user or p_user is null)
    union all select amount_paise from public.shared_expenses where trip_id=p_trip and status='approved'
      and ((funding_source='personal' and payer_id=p_user) or (funding_source='pool' and p_user is null))
    union all select -s.amount_paise from public.shared_expense_splits s join public.shared_expenses e on e.id=s.expense_id
      where s.trip_id=p_trip and s.participant_id=p_user and e.status='approved'
    union all select amount_paise from public.shared_payments where trip_id=p_trip and status='confirmed' and payer_id is not distinct from p_user
    union all select -amount_paise from public.shared_payments where trip_id=p_trip and status='confirmed' and recipient_id=p_user
  ) entries
$$;
revoke all on function spendly_private.lock_ledger(uuid),spendly_private.balance(uuid,uuid) from public,anon,authenticated;

-- Allow the treasurer to record cash received once. An identical retry has no extra
-- effect.
create function public.record_shared_contribution(p_trip uuid,p_request uuid,p_member uuid,p_amount bigint,p_day date,p_notes text)
returns void language plpgsql security definer set search_path='' as $$
declare keeper uuid:=spendly_private.lock_ledger(p_trip); actor uuid:=spendly_private.actor_id();
begin
  -- The custodian records money actually received.
  if actor<>keeper then raise insufficient_privilege; end if;
  insert into public.shared_contributions(id,trip_id,member_id,recorded_by,amount_paise,paid_on,notes)
    values(p_request,p_trip,p_member,actor,p_amount,p_day,p_notes) on conflict(id) do nothing;
  if not exists(select from public.shared_contributions where id=p_request and
    (trip_id,member_id,recorded_by,amount_paise,paid_on,notes)=(p_trip,p_member,actor,p_amount,p_day,p_notes))
    then raise exception 'Conflicting request'; end if;
end $$;

-- Record a pending peer payment or treasurer refund within the current debt and claim
-- limits.
create function public.request_shared_payment(p_trip uuid,p_request uuid,p_pool boolean,p_recipient uuid,p_amount bigint)
returns void language plpgsql security definer set search_path='' as $$
declare keeper uuid:=spendly_private.lock_ledger(p_trip); actor uuid:=spendly_private.actor_id();
  payer uuid:=case when p_pool then null else actor end;
begin
  if p_pool and actor<>keeper then raise insufficient_privilege; end if;
  if exists(select from public.shared_payments where id=p_request and trip_id=p_trip and requested_by=actor
     and payer_id is not distinct from payer and recipient_id=p_recipient and amount_paise=p_amount) then return; end if;
  if p_amount>least(-spendly_private.balance(p_trip,payer),spendly_private.balance(p_trip,p_recipient))
    then raise exception 'Amount exceeds outstanding balance'; end if;
  insert into public.shared_payments(id,trip_id,payer_id,recipient_id,requested_by,amount_paise)
    values(p_request,p_trip,payer,p_recipient,actor,p_amount);
end $$;

-- Only the recipient can decide an ordinary payment. A treasurer’s own refund needs a
-- different trip member.
create function public.decide_shared_payment(p_trip uuid,p_payment uuid,p_confirm boolean)
returns void language plpgsql security definer set search_path='' as $$
declare actor uuid:=spendly_private.actor_id(); payment public.shared_payments;
  decision text:=case when p_confirm then 'confirmed' else 'rejected' end;
begin
  perform spendly_private.lock_ledger(p_trip);
  select * into strict payment from public.shared_payments where trip_id=p_trip and id=p_payment;
  if p_confirm is null then raise exception 'Decision required'; end if;
  if actor=payment.requested_by or (payment.recipient_id<>payment.requested_by and actor<>payment.recipient_id)
    then raise insufficient_privilege; end if;
  if payment.status=decision and payment.decided_by=actor then return; end if;
  if payment.status<>'pending' then raise exception 'Payment already reviewed'; end if;
  if p_confirm and payment.amount_paise>least(-spendly_private.balance(p_trip,payment.payer_id),
      spendly_private.balance(p_trip,payment.recipient_id)) then raise exception 'Balance has changed'; end if;
  update public.shared_payments set status=decision,decided_by=actor,decided_at=clock_timestamp() where id=p_payment;
end $$;
-- Save the expense and exact participant shares together. An incorrect total rolls the
-- operation back.
create function public.submit_shared_expense(p_trip uuid,p_request uuid,p_title text,p_category text,p_day date,
  p_amount bigint,p_payer uuid,p_source text,p_notes text,p_splits jsonb) returns uuid
language plpgsql security definer set search_path='' as $$
declare actor uuid:=spendly_private.actor_id(); expense uuid; previous public.shared_expenses;
begin
  perform spendly_private.lock_ledger(p_trip);
  select * into previous from public.shared_expenses where submitted_by=actor and request_id=p_request;
  if found then
    if (previous.trip_id,previous.title,previous.category,previous.expense_date,previous.amount_paise,previous.payer_id,
        previous.funding_source,previous.notes) is distinct from (p_trip,p_title,p_category,p_day,p_amount,p_payer,p_source,p_notes)
        or p_splits is distinct from (select jsonb_object_agg(participant_id,amount_paise)
          from public.shared_expense_splits where expense_id=previous.id) then raise exception 'Conflicting request'; end if;
    return previous.id;
  end if;
  insert into public.shared_expenses(trip_id,submitted_by,payer_id,request_id,title,category,expense_date,amount_paise,funding_source,notes)
    values(p_trip,actor,p_payer,p_request,p_title,p_category,p_day,p_amount,p_source,p_notes) returning id into expense;
  insert into public.shared_expense_splits select p_trip,expense,key::uuid,value::text::bigint from jsonb_each(p_splits);
  if (select sum(amount_paise) from public.shared_expense_splits where expense_id=expense) is distinct from p_amount
    then raise exception 'Allocations must total the expense'; end if;
  return expense;
end $$;
-- Require a pending submission and its treasurer. An approved pool purchase needs enough
-- available cash.
create function public.review_shared_expense(p_trip uuid,p_expense uuid,p_approve boolean,p_reason text)
returns void language plpgsql security definer set search_path='' as $$
declare keeper uuid:=spendly_private.lock_ledger(p_trip); expense public.shared_expenses;
begin
  if keeper<>spendly_private.actor_id() then raise insufficient_privilege; end if;
  select * into strict expense from public.shared_expenses where trip_id=p_trip and id=p_expense;
  if expense.status<>'pending' then raise exception 'Expense already reviewed'; end if;
  if p_approve and expense.funding_source='pool' and expense.amount_paise > -spendly_private.balance(p_trip,null)
    then raise exception 'Insufficient pool funds'; end if;
  update public.shared_expenses set status=case when p_approve then 'approved' else 'rejected' end,
    reviewed_by=keeper,reviewed_at=clock_timestamp(),review_reason=left(p_reason,2000) where id=p_expense;
end $$;
-- Return one balance per member plus the pool. Text preserves exact integers for clients
-- with limited numeric precision.
create function public.shared_balances(p_trip uuid) returns table(member_id uuid,net_paise text)
language plpgsql stable security definer set search_path='' as $$
begin
  if not spendly_private.is_member(p_trip) then raise insufficient_privilege; end if;
  return query select m.user_id,spendly_private.balance(p_trip,m.user_id)::text from public.trip_members m where trip_id=p_trip
    union all select null::uuid,spendly_private.balance(p_trip,null)::text;
end $$;
revoke all on function public.shared_balances(uuid),public.submit_shared_expense(uuid,uuid,text,text,date,bigint,uuid,text,text,jsonb),
 public.review_shared_expense(uuid,uuid,boolean,text),public.request_shared_payment(uuid,uuid,boolean,uuid,bigint),
 public.decide_shared_payment(uuid,uuid,boolean),public.record_shared_contribution(uuid,uuid,uuid,bigint,date,text) from public,anon,authenticated;
grant execute on function public.shared_balances(uuid),public.submit_shared_expense(uuid,uuid,text,text,date,bigint,uuid,text,text,jsonb),
 public.review_shared_expense(uuid,uuid,boolean,text),public.request_shared_payment(uuid,uuid,boolean,uuid,bigint),
 public.decide_shared_payment(uuid,uuid,boolean),public.record_shared_contribution(uuid,uuid,uuid,bigint,date,text) to authenticated;
commit;
