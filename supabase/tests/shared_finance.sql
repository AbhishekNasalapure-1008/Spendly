-- FACULTY EXPLANATION:
-- "These database tests check payment decisions, competing refunds and the exact balances
-- after approval."
-- Disposable database only. All fixtures roll back.
begin;
set local plpgsql.check_asserts=on;
-- In this disposable transaction, simulate a signed-in identity for each role check.
create function pg_temp.identify(u uuid) returns void language plpgsql as $$
begin
 perform set_config('request.jwt.claim.sub',u::text,true);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u,'is_anonymous',false)::text,true);
end $$;
-- Exercise separate requester and reviewer identities before rolling back all sample
-- records.
do $$
declare a uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); outsider uuid:=gen_random_uuid();
 t uuid; invite text; refund uuid:=gen_random_uuid(); competing uuid:=gen_random_uuid();
 rejected uuid:=gen_random_uuid(); expense uuid; contribution uuid:=gen_random_uuid();
begin
 insert into auth.users(id) values(a),(b),(outsider);
 set local role authenticated;
 perform pg_temp.identify(a);
 t:=public.create_shared_trip('Finance tests','','A');
 invite:=public.issue_trip_invite(t);
 perform public.record_shared_contribution(t,contribution,a,10000,current_date,'');
 perform public.record_shared_contribution(t,contribution,a,10000,current_date,'');
 perform public.request_shared_payment(t,refund,true,a,10000);
 perform public.request_shared_payment(t,competing,true,a,10000);
 perform public.request_shared_payment(t,rejected,true,a,5000);
 begin perform public.decide_shared_payment(t,refund,true); raise exception 'Self confirmed';
 exception when insufficient_privilege then null; end;
 assert (select status='pending' from public.shared_payments where id=refund);
 assert (select net_paise='10000' from public.shared_balances(t) where member_id=a);
 perform pg_temp.identify(outsider);
 begin perform public.decide_shared_payment(t,refund,true); raise exception 'Outsider confirmed';
 exception when insufficient_privilege then null; end;
 assert not exists(select from public.shared_payments);
 perform pg_temp.identify(b);
 perform public.join_shared_trip(invite,'B');
 perform public.decide_shared_payment(t,rejected,false);
 assert (select net_paise='10000' from public.shared_balances(t) where member_id=a);
 perform public.decide_shared_payment(t,refund,true);
 perform public.decide_shared_payment(t,refund,true);
 assert (select count(*)=3 from public.shared_payments where trip_id=t);
 assert (select decided_by=b and requested_by=a and decided_at is not null from public.shared_payments where id=refund);
 assert not exists(select from public.shared_balances(t) where net_paise<>'0');
 begin perform public.decide_shared_payment(t,competing,true); raise exception 'Overpayment accepted';
 exception when raise_exception then if sqlerrm<>'Balance has changed' then raise; end if; end;
 begin update public.shared_payments set status='confirmed' where id=competing; raise exception 'Direct update succeeded';
 exception when insufficient_privilege then null; end;
 expense:=public.submit_shared_expense(t,gen_random_uuid(),'Hotel','Stay',current_date,150000,b,'personal','',
   jsonb_build_object(a,75000,b,75000));
 assert not exists(select from public.shared_balances(t) where net_paise<>'0');
 begin perform public.review_shared_expense(t,expense,true,''); raise exception 'Member approved';
 exception when insufficient_privilege then null; end;
 perform pg_temp.identify(a);
 perform public.review_shared_expense(t,expense,true,'');
 assert (select net_paise='75000' from public.shared_balances(t) where member_id=b);
 assert (select net_paise='-75000' from public.shared_balances(t) where member_id=a);
 refund:=gen_random_uuid();
 perform public.request_shared_payment(t,refund,false,b,75000);
 perform pg_temp.identify(b);
 perform public.decide_shared_payment(t,refund,true);
 assert not exists(select from public.shared_balances(t) where net_paise<>'0');
 expense:=public.submit_shared_expense(t,gen_random_uuid(),'Bus','Travel',current_date,333,b,'pool','',jsonb_build_object(a,166,b,167));
 perform pg_temp.identify(a);
 begin perform public.review_shared_expense(t,expense,true,'');raise exception 'Unfunded pool approved';
 exception when raise_exception then if sqlerrm<>'Insufficient pool funds' then raise;end if;end;
 perform public.record_shared_contribution(t,gen_random_uuid(),b,400,current_date,'Bus fare');
 perform public.review_shared_expense(t,expense,true,'');
 assert (select net_paise='-67' from public.shared_balances(t) where member_id is null);
 assert (select net_paise='233' from public.shared_balances(t) where member_id=b);
 assert (select net_paise='-166' from public.shared_balances(t) where member_id=a);
end $$;
rollback;
