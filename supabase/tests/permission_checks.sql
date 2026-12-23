-- =============================================================
-- permission_checks.sql — 역할별 권한 점검 (demo_seed.sql 실행 후)
--
-- 각 항목을 해당 사용자로 로그인한 것처럼 실행하고, 기대와 다르면 예외를 던진다.
-- 마지막에 rollback 하므로 데이터는 바뀌지 않는다.
-- =============================================================

begin;

create function pg_temp.login(p_email text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    (select json_build_object('sub', id, 'role', 'authenticated')::text from auth.users where email = p_email), true);
end $$;

create function pg_temp.expect_error(p_sql text, p_label text) returns text language plpgsql as $$
begin
  execute p_sql;
  raise exception 'FAIL: % — 막혀야 하는데 실행됨', p_label;
exception
  when raise_exception then
    if sqlerrm like 'FAIL:%' then raise; end if;
    return 'ok  ' || p_label || ' → ' || sqlerrm;
  when insufficient_privilege then
    return 'ok  ' || p_label || ' → ' || sqlerrm;
end $$;

create function pg_temp.expect(p_ok boolean, p_label text) returns text language plpgsql as $$
begin
  if not p_ok then raise exception 'FAIL: %', p_label; end if;
  return 'ok  ' || p_label;
end $$;

grant execute on all functions in schema pg_temp to authenticated;

create temp table results (line text);
grant insert, select on results to authenticated;

-- 알바생 -------------------------------------------------------
select pg_temp.login('staff2@example.com');
set local role authenticated;
insert into results select pg_temp.expect(
  (select count(*) from public.work_records r join public.store_members m on m.id = r.store_member_id where m.user_id <> auth.uid()) = 0,
  '알바생은 다른 직원의 근무기록을 볼 수 없다');
insert into results select pg_temp.expect(
  (select count(*) from public.payrolls p join public.store_members m on m.id = p.store_member_id where m.user_id <> auth.uid()) = 0,
  '알바생은 다른 직원의 급여를 볼 수 없다');
reset role;

select pg_temp.login('staff1@example.com');
set local role authenticated;
with u as (
  update public.work_records set end_time = '20:00'
  where status = 'APPROVED' and store_member_id in (select id from public.store_members where user_id = auth.uid())
  returning 1)
insert into results select pg_temp.expect((select count(*) from u) = 0, '알바생은 승인된 근무를 직접 고칠 수 없다');
with u as (
  update public.work_records set status = 'APPROVED'
  where status = 'SUBMITTED' and store_member_id in (select id from public.store_members where user_id = auth.uid())
  returning 1)
insert into results select pg_temp.expect((select count(*) from u) = 0, '알바생은 본인 근무를 승인할 수 없다');
insert into results select pg_temp.expect_error(
  $$select public.set_wage((select id from public.store_members where user_id = auth.uid()), 20000, date '2026-12-15')$$,
  '알바생은 본인 시급을 바꿀 수 없다');
insert into results select pg_temp.expect_error(
  $$select public.join_store_as_manager('WRONGCODE')$$,
  '잘못된 초대 코드로는 매니저가 될 수 없다');
reset role;

-- 매니저 -------------------------------------------------------
select pg_temp.login('manager@example.com');
set local role authenticated;
insert into results select pg_temp.expect(
  (select count(*) from public.stores) = 1,
  '매니저는 담당 매장만 볼 수 있다 (같은 사장님의 다른 매장 제외)');
with u as (
  update public.payrolls set status = 'CONFIRMED', confirmed_at = now() where status = 'CALCULATED' returning 1)
insert into results select pg_temp.expect((select count(*) from u) = 0, '매니저는 급여를 확정할 수 없다');
insert into results select pg_temp.expect_error(
  $$select public.manager_delete_approved_work(r.id, r.updated_at)
    from public.work_records r join public.store_members m on m.id = r.store_member_id
    join public.profiles p on p.id = m.user_id
    where p.name = '박서연' and r.work_date = date '2026-11-02'$$,
  '지급 완료된 달의 근무는 삭제할 수 없다');
reset role;

-- 사장님 -------------------------------------------------------
select pg_temp.login('owner@example.com');
set local role authenticated;
insert into results select pg_temp.expect_error(
  $$update public.payrolls set status = 'CALCULATED' where status = 'PAID'$$,
  '지급 완료된 급여는 되돌릴 수 없다');
insert into results select pg_temp.expect_error(
  $$select public.calculate_payroll(m.id, 2026, 11) from public.store_members m
    where m.store_id = (select id from public.stores where name = '데모카페 중앙점') limit 1$$,
  '확정된 달의 급여는 다시 계산할 수 없다');
reset role;

select line as "권한 점검 결과" from results;

rollback;
