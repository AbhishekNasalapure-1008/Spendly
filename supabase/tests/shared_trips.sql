-- FACULTY EXPLANATION:
-- "These disposable trip fixtures check membership, invitations and separation between
-- unrelated users."
-- Run as database owner on an isolated migrated test database.
begin;
set local plpgsql.check_asserts = on;
do $$
declare
  users uuid[] := array(select gen_random_uuid() from generate_series(1,6));
  trip uuid; other_trip uuid; invite uuid; code text; expired_code text;
begin
  insert into auth.users(id) select unnest(users);
  set local role authenticated;
  perform set_config('request.jwt.claim.sub', users[1]::text, true);
  perform set_config('request.jwt.claims', jsonb_build_object('sub',users[1],'is_anonymous',false)::text,true);
  assert not has_function_privilege(current_user,'spendly_private.ensure_profile(text)','execute');
  trip := public.create_shared_trip('Field visit', 'Test', 'Treasurer');
  assert (select count(*) = 1 from public.trip_members where trip_id = trip);
  perform public.edit_shared_trip(trip,'Study tour','Class trip');
  code := public.issue_trip_invite(trip);
  select id into strict invite from public.trip_invites where trip_id = trip;
  begin
    perform token_hash from public.trip_invites;
    raise exception 'Invite hashes are readable';
  exception when insufficient_privilege then null; end;
  for i in 2..5 loop
    perform set_config('request.jwt.claim.sub', users[i]::text, true);
    perform set_config('request.jwt.claims', jsonb_build_object('sub',users[i],'is_anonymous',false)::text,true);
    assert not exists(select 1 from public.trips where id = trip);
    assert not exists(select 1 from public.profiles where id = users[1]);
    assert public.join_shared_trip(code, 'Student ' || i) = trip;
    assert public.join_shared_trip(code, 'Student ' || i) = trip;
    assert (select count(*) = i from public.trip_members where trip_id = trip);
    assert (select name = 'Study tour' from public.trips where id = trip);
    assert exists(select 1 from public.profiles where id = users[1]);
    assert not exists(select 1 from public.trip_invites where id = invite);
  end loop;
  begin
    perform public.issue_trip_invite(trip);
    raise exception 'Member issued an invite';
  exception when insufficient_privilege then null; end;
  begin
    perform public.revoke_trip_invite(invite);
    raise exception 'Member revoked an invite';
  exception when insufficient_privilege then null; end;
  begin
    perform public.edit_shared_trip(trip,'Wrong','');
    raise exception 'Member edited protected settings';
  exception when insufficient_privilege then null; end;
  begin
    insert into public.trip_members(trip_id,user_id) values(trip,users[6]);
    raise exception 'Direct membership insertion accepted';
  exception when insufficient_privilege then null; end;
  perform set_config('request.jwt.claim.sub', users[1]::text, true);
    perform set_config('request.jwt.claims', jsonb_build_object('sub',users[1],'is_anonymous',false)::text,true);
  perform public.revoke_trip_invite(invite);
  expired_code := public.issue_trip_invite(trip);
  reset role;
  update public.trip_invites set created_at = now()-interval '8 days', expires_at = now()-interval '1 day'
    where trip_id = trip and revoked_at is null;
  set local role authenticated;
  perform set_config('request.jwt.claim.sub', users[6]::text, true);
    perform set_config('request.jwt.claims', jsonb_build_object('sub',users[6],'is_anonymous',false)::text,true);
  other_trip := public.create_shared_trip('Private','', 'Other treasurer');
  assert (select count(*) = 1 from public.trips);
  assert not exists(select 1 from public.trip_members where trip_id = trip);
  foreach code in array array[code, expired_code, 'invalid'] loop
    begin
      perform public.join_shared_trip(code,'Outsider');
      raise exception 'Invalid invite admitted a member';
    exception when invalid_parameter_value then null; end;
  end loop;
  perform set_config('request.jwt.claim.sub', users[1]::text, true);
    perform set_config('request.jwt.claims', jsonb_build_object('sub',users[1],'is_anonymous',false)::text,true);
  assert not exists(select 1 from public.trips where id = other_trip);
  assert (select count(*) = 5 from public.trip_members);
  assert not exists(select 1 from public.profiles where id = users[6]);
  assert exists(select 1 from public.profiles where id = users[1]);
  code := public.issue_trip_invite(trip);
  -- Keep the treasurer's sub: the anonymous-session guard must independently deny access.
  perform set_config('request.jwt.claims',jsonb_build_object('sub',users[1],'is_anonymous',true)::text,true);
  assert not exists(select 1 from public.profiles);
  assert not exists(select 1 from public.trips);
  assert not exists(select 1 from public.trip_members);
  assert not exists(select id from public.trip_invites);
  begin
    perform public.create_shared_trip('Denied','','Guest');
    raise exception 'Anonymous Auth session created trip';
  exception when insufficient_privilege then null; end;
  begin
    perform public.issue_trip_invite(trip);
    raise exception 'Anonymous Auth session issued invitation';
  exception when insufficient_privilege then null; end;
  begin
    perform public.join_shared_trip(code,'Guest');
    raise exception 'Anonymous Auth session redeemed valid invitation';
  exception when insufficient_privilege then null; end;
  set local role anon;
  begin
    perform public.create_shared_trip('Guest','','Anonymous');
    raise exception 'Anonymous creation succeeded';
  exception when insufficient_privilege then null; end;
  reset role;
end $$;
rollback;
