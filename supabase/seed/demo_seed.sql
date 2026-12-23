-- =============================================================
-- demo_seed.sql — 데모용 가상 데이터 (실제 매장·직원 정보 없음)
--
-- 준비: Supabase Dashboard > Authentication > Users > Add user 로
--       아래 4개 계정을 만든다 (Auto Confirm User 체크, 비밀번호는 4개 모두 같게).
--         owner@example.com    사장님
--         manager@example.com  매니저
--         staff1@example.com   알바생 1
--         staff2@example.com   알바생 2
-- 실행: 0001~0019 마이그레이션을 적용한 뒤 SQL Editor에서 전체 실행.
--       (계정과 마이그레이션 중 무엇을 먼저 했든 상관없다.)
--
-- 모든 데이터는 실제 앱과 같은 경로로 넣는다. 각 단계마다 해당 사용자로
-- 로그인한 것처럼 JWT를 설정하고 authenticated 역할로 바꿔서 실행하므로,
-- RLS 정책·RPC·상태 전이 트리거를 그대로 통과해야만 시드가 끝까지 실행된다.
-- =============================================================

begin;

-- 0. 계정 확인 -------------------------------------------------
do $$
declare v_missing text;
begin
  select string_agg(e, ', ') into v_missing
  from unnest(array['owner@example.com','manager@example.com','staff1@example.com','staff2@example.com']) e
  where not exists (select 1 from auth.users u where u.email = e);
  if v_missing is not null then
    raise exception '먼저 Authentication > Users 에서 계정을 만들어 주세요: %', v_missing;
  end if;
  if exists (select 1 from public.stores s join public.profiles p on p.id = s.owner_id where p.email = 'owner@example.com') then
    raise exception '이미 데모 데이터가 있습니다.';
  end if;
end $$;

-- 마이그레이션보다 계정을 먼저 만든 경우 가입 트리거가 돌지 않아 프로필이 비어 있다. 빠진 프로필을 채운다.
insert into public.profiles (id, name, email)
select id, split_part(email, '@', 1), email
from auth.users
where email in ('owner@example.com', 'manager@example.com', 'staff1@example.com', 'staff2@example.com')
on conflict (id) do nothing;

-- 각 단계에서 쓸 사용자 JWT를 미리 만들어 둔다 (auth.users 는 postgres 역할로만 조회 가능).
select set_config('demo.owner',   (select json_build_object('sub', id, 'role', 'authenticated')::text from auth.users where email = 'owner@example.com'),   true);
select set_config('demo.manager', (select json_build_object('sub', id, 'role', 'authenticated')::text from auth.users where email = 'manager@example.com'), true);
select set_config('demo.staff1',  (select json_build_object('sub', id, 'role', 'authenticated')::text from auth.users where email = 'staff1@example.com'),  true);
select set_config('demo.staff2',  (select json_build_object('sub', id, 'role', 'authenticated')::text from auth.users where email = 'staff2@example.com'),  true);

-- 1. 사장님: 프로필, 매장 2곳 ----------------------------------
select set_config('request.jwt.claims', current_setting('demo.owner'), true);
set local role authenticated;

update public.profiles set name = '한지원' where id = auth.uid();

insert into public.stores (name, owner_id, address, week_start_day)
values ('데모카페 중앙점', auth.uid(), '데모시 중앙로 1', 1),
       ('데모카페 강변점', auth.uid(), '데모시 강변로 2', 1);

select public.set_store_operating_hours(id, '09:00', '22:00')
from public.stores where owner_id = auth.uid();

select set_config('demo.store', id::text, true),
       set_config('demo.join_code', join_code, true)
from public.stores where owner_id = auth.uid() and name = '데모카페 중앙점';

select set_config('demo.invite', invite_code, true)
from public.store_manager_invites where store_id = current_setting('demo.store')::uuid;

-- 2. 매니저·알바생: 코드로 매장 참여 ----------------------------
reset role;
select set_config('request.jwt.claims', current_setting('demo.manager'), true);
set local role authenticated;
update public.profiles set name = '이도윤' where id = auth.uid();
select public.join_store_as_manager(current_setting('demo.invite'));

reset role;
select set_config('request.jwt.claims', current_setting('demo.staff1'), true);
set local role authenticated;
update public.profiles set name = '박서연' where id = auth.uid();
select public.join_store_by_code(current_setting('demo.join_code'));

reset role;
select set_config('request.jwt.claims', current_setting('demo.staff2'), true);
set local role authenticated;
update public.profiles set name = '최민준' where id = auth.uid();
select public.join_store_by_code(current_setting('demo.join_code'));

-- 3. 사장님: 입사일과 시급 (박서연은 12월에 시급 인상) ----------
reset role;
select set_config('request.jwt.claims', current_setting('demo.owner'), true);
set local role authenticated;

update public.store_members set joined_at = date '2026-11-01'
where store_id = current_setting('demo.store')::uuid;

select public.set_wage(m.id, w.wage, date '2026-11-01', '입사 시급')
from public.store_members m
join public.profiles p on p.id = m.user_id
join (values ('이도윤', 12000), ('박서연', 10320), ('최민준', 10320)) w(name, wage) on w.name = p.name
where m.store_id = current_setting('demo.store')::uuid;

select public.set_wage(m.id, 10800, date '2026-12-01', '근무 6주 경과 인상')
from public.store_members m join public.profiles p on p.id = m.user_id
where m.store_id = current_setting('demo.store')::uuid and p.name = '박서연';

-- 4. 알바생: 근무 입력(임시저장) → 제출 -------------------------
-- 박서연: 월·수·금·토 10:00~16:00, 휴게 30분 → 주 22시간 (주휴수당 발생)
reset role;
select set_config('request.jwt.claims', current_setting('demo.staff1'), true);
set local role authenticated;

insert into public.work_records (store_member_id, work_date, start_time, end_time, break_minutes)
select m.id, d::date, '10:00', '16:00', 30
from public.store_members m, generate_series(date '2026-11-02', date '2026-12-22', interval '1 day') d
where m.user_id = auth.uid() and extract(isodow from d) in (1, 3, 5, 6);

update public.work_records set status = 'SUBMITTED', submitted_at = now()
where store_member_id in (select id from public.store_members where user_id = auth.uid())
  and work_date <= date '2026-12-19';

-- 최민준: 화·목 17:00~22:00 → 주 10시간 (15시간 미만이라 주휴수당 없음)
reset role;
select set_config('request.jwt.claims', current_setting('demo.staff2'), true);
set local role authenticated;

insert into public.work_records (store_member_id, work_date, start_time, end_time, break_minutes, memo)
select m.id, d::date, '17:00', '22:00', 0, null
from public.store_members m, generate_series(date '2026-11-03', date '2026-12-17', interval '1 day') d
where m.user_id = auth.uid() and extract(isodow from d) in (2, 4);

update public.work_records set status = 'SUBMITTED', submitted_at = now()
where store_member_id in (select id from public.store_members where user_id = auth.uid());

-- 5. 매니저: 본인 근무 입력, 알바생 근무 승인·반려 ---------------
reset role;
select set_config('request.jwt.claims', current_setting('demo.manager'), true);
set local role authenticated;

-- 매니저 본인: 평일 13:00~21:00, 휴게 60분 (본인 근무는 저장 즉시 승인)
insert into public.work_records (store_member_id, work_date, start_time, end_time, break_minutes, status, approved_by, approved_at)
select m.id, d::date, '13:00', '21:00', 60, 'APPROVED', auth.uid(), now()
from public.store_members m, generate_series(date '2026-11-02', date '2026-12-22', interval '1 day') d
where m.user_id = auth.uid() and m.role = 'MANAGER' and extract(isodow from d) between 1 and 5;

-- 11월과 12월 둘째 주까지 승인. 박서연의 12월 셋째 주는 승인 대기로 남긴다.
update public.work_records r set status = 'APPROVED', approved_by = auth.uid(), approved_at = now()
from public.store_members m join public.profiles p on p.id = m.user_id
where r.store_member_id = m.id and m.role = 'EMPLOYEE' and r.status = 'SUBMITTED'
  and (r.work_date <= date '2026-12-13' or p.name = '최민준')
  and not (p.name = '최민준' and r.work_date = date '2026-12-10');

-- 반려 1건: 사유와 함께 돌려보낸다.
update public.work_records r set status = 'REJECTED', reject_reason = '이날은 18:00부터 근무로 기록돼 있어요. 출근 시각을 확인해 다시 제출해 주세요.'
from public.store_members m join public.profiles p on p.id = m.user_id
where r.store_member_id = m.id and p.name = '최민준' and r.work_date = date '2026-12-10';

-- 6. 사장님: 11월 급여 계산 → 확정 → 지급 완료 -------------------
reset role;
select set_config('request.jwt.claims', current_setting('demo.owner'), true);
set local role authenticated;

select public.calculate_payroll(m.id, 2026, 11)
from public.store_members m where m.store_id = current_setting('demo.store')::uuid;

update public.payrolls set status = 'CONFIRMED', confirmed_by = auth.uid(), confirmed_at = now()
where year = 2026 and month = 11
  and store_member_id in (select id from public.store_members where store_id = current_setting('demo.store')::uuid);

update public.payrolls set status = 'PAID'
where year = 2026 and month = 11
  and store_member_id in (select id from public.store_members where store_id = current_setting('demo.store')::uuid);

reset role;

-- 결과 요약
select p.name, m.role, py.year, py.month, py.work_minutes / 60.0 as work_hours,
       py.allowance_minutes / 60.0 as allowance_hours, py.base_pay, py.allowance_pay, py.total_pay, py.status
from public.payrolls py
join public.store_members m on m.id = py.store_member_id
join public.profiles p on p.id = m.user_id
order by m.role, p.name;

commit;
