-- FACULTY EXPLANATION:
-- "I use membership records to control who can see a cloud trip and who can manage it."
begin;
-- Pin object ownership to the trusted Supabase migration role.
set local role postgres;

create schema spendly_private;
revoke all on schema spendly_private from public, anon, authenticated;
grant usage on schema spendly_private to authenticated;

-- The profile key links one display name to a Supabase Auth identity.
create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text not null check (length(trim(display_name)) between 1 and 80),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
-- Each trip points to the profile authorized to manage invitations and settings.
create table public.trips (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(trim(name)) between 1 and 120),
  description text not null default '' check (length(description) <= 1000),
  treasurer_id uuid not null references public.profiles(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index trips_treasurer on public.trips(treasurer_id);
-- One user can belong to several trips, but the unique pair prevents joining the same trip
-- twice.
create table public.trip_members (
  id uuid primary key default gen_random_uuid(),
  trip_id uuid not null references public.trips(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (trip_id, user_id)
);
create index trip_members_by_user on public.trip_members(user_id, trip_id);
create table public.trip_invites (
  -- Store the invitation digest, expiry and revocation time so the original bearer code
  -- stays private.
  id uuid primary key default gen_random_uuid(),
  trip_id uuid not null references public.trips(id) on delete cascade,
  token_hash bytea not null unique,
  expires_at timestamptz not null default (now() + interval '7 days'),
  revoked_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (expires_at > created_at)
);
create index trip_invites_by_trip on public.trip_invites(trip_id, created_at);

-- Row Level Security checks each visible row. Grants determine which operations clients
-- may request.
alter table public.profiles enable row level security;
alter table public.trips enable row level security;
alter table public.trip_members enable row level security;
alter table public.trip_invites enable row level security;
revoke all on public.profiles, public.trips, public.trip_members, public.trip_invites
  from public, anon, authenticated;
grant select on public.profiles, public.trips, public.trip_members to authenticated;
grant select (id, trip_id, expires_at, revoked_at, created_at, updated_at)
  on public.trip_invites to authenticated;

-- Only verified, non-anonymous Auth identities may access cloud trips.
-- Missing claims fail closed, including calls outside a user request.
-- Read the caller ID only when the session explicitly identifies a non-anonymous account.
create function spendly_private.actor_id() returns uuid
language sql stable security invoker set search_path = '' as $$
  select case when (auth.jwt()->'is_anonymous') = 'false'::jsonb then auth.uid() end
$$;
revoke all on function spendly_private.actor_id() from public, anon, authenticated;
grant execute on function spendly_private.actor_id() to authenticated;

-- The membership policy cannot query itself under RLS. This helper answers
-- only for the calling identity and never accepts a caller-supplied user ID.
-- Check this caller’s membership without asking the roster policy to evaluate itself.
create function spendly_private.is_member(p_trip uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists(select 1 from public.trip_members
                where trip_id = p_trip and user_id = (select spendly_private.actor_id()))
$$;
revoke all on function spendly_private.is_member(uuid) from public, anon, authenticated;
grant execute on function spendly_private.is_member(uuid) to authenticated;

-- A trip is visible only to its own members.
create policy member_reads_trip on public.trips for select to authenticated
  using (spendly_private.is_member(id));
-- Members can see who else belongs to their trip.
create policy member_reads_roster on public.trip_members for select to authenticated
  using (spendly_private.is_member(trip_id));
-- A profile is visible to its owner and to people who share a trip with that owner.
create policy member_reads_peer_profile on public.profiles for select to authenticated
  using (id = (select spendly_private.actor_id()) or exists(
    select 1 from public.trip_members m where m.user_id = profiles.id
      and spendly_private.is_member(m.trip_id)
  ));
-- Only the treasurer can list invitation metadata. The column grants exclude token hashes.
create policy treasurer_reads_invite_metadata on public.trip_invites for select to authenticated
  using (exists(select 1 from public.trips t
                where t.id = trip_id and t.treasurer_id = (select spendly_private.actor_id())));

-- Create a missing profile from the authenticated ID when a protected operation needs it.
create function spendly_private.ensure_profile(p_display_name text) returns uuid
language plpgsql security invoker set search_path = '' as $$
declare actor uuid := spendly_private.actor_id();
begin
  if actor is null then
    raise exception 'Sign in with your cloud account' using errcode = '42501';
  end if;
  insert into public.profiles(id, display_name) values (actor, trim(p_display_name))
    on conflict (id) do nothing;
  return actor;
end $$;
revoke all on function spendly_private.ensure_profile(text) from public, anon, authenticated;

-- Create the trip and its first membership together. The caller becomes treasurer and
-- receives the trip ID.
create function public.create_shared_trip(p_name text, p_description text, p_display_name text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare actor uuid := spendly_private.ensure_profile(p_display_name); trip uuid;
begin
  insert into public.trips(name, description, treasurer_id)
    values(trim(p_name), trim(p_description), actor) returning id into trip;
  insert into public.trip_members(trip_id, user_id) values(trip, actor);
  return trip;
end $$;

-- Change the name and description only if the caller is the stored treasurer.
create function public.edit_shared_trip(p_trip uuid, p_name text, p_description text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  update public.trips set name = trim(p_name), description = trim(p_description), updated_at = now()
    where id = p_trip and treasurer_id = spendly_private.actor_id();
  if not found then raise exception 'Treasurer required' using errcode = '42501'; end if;
end $$;

-- For the treasurer, return a fresh invitation once and keep its digest for future checks.
create function public.issue_trip_invite(p_trip uuid) returns text
language plpgsql security definer set search_path = '' as $$
declare code text;
begin
  if not exists(select 1 from public.trips where id = p_trip and treasurer_id = spendly_private.actor_id()) then
    raise exception 'Treasurer required' using errcode = '42501';
  end if;
  -- Two independent UUIDv4 values provide 244 random bits. Return the
  -- bearer code once; keep only its SHA-256 digest for subsequent lookups.
  code := replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');
  insert into public.trip_invites(trip_id, token_hash) values(p_trip, sha256(convert_to(code, 'UTF8')));
  return code;
end $$;

-- Mark this invitation revoked after checking the treasurer of its own trip.
create function public.revoke_trip_invite(p_invite uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  update public.trip_invites i set revoked_at = coalesce(i.revoked_at, now()), updated_at = now()
    from public.trips t where i.id = p_invite and i.trip_id = t.id and t.treasurer_id = spendly_private.actor_id();
  if not found then raise exception 'Treasurer required' using errcode = '42501'; end if;
end $$;

-- Validate the code and expiry under a lock, then add the caller once and return the trip
-- ID.
create function public.join_shared_trip(p_code text, p_display_name text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare trip uuid; actor uuid;
begin
  if spendly_private.actor_id() is null then
    raise exception 'Sign in with your cloud account' using errcode = '42501';
  end if;
  -- Lock against a concurrent revocation until the membership transaction ends.
  select trip_id into trip from public.trip_invites
    where token_hash = sha256(convert_to(lower(trim(p_code)), 'UTF8'))
      and revoked_at is null and expires_at > clock_timestamp() for share;
  if not found then raise exception 'Invalid, expired or revoked invitation' using errcode = '22023'; end if;
  actor := spendly_private.ensure_profile(p_display_name);
  insert into public.trip_members(trip_id, user_id) values(trip, actor)
    on conflict (trip_id, user_id) do nothing;
  return trip;
end $$;

revoke all on function public.create_shared_trip(text,text,text), public.edit_shared_trip(uuid,text,text),
  public.issue_trip_invite(uuid), public.revoke_trip_invite(uuid), public.join_shared_trip(text,text)
  from public, anon, authenticated;
grant execute on function public.create_shared_trip(text,text,text), public.edit_shared_trip(uuid,text,text),
  public.issue_trip_invite(uuid), public.revoke_trip_invite(uuid), public.join_shared_trip(text,text)
  to authenticated;
commit;
