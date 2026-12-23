# Salary Flow — 아르바이트 근무·급여 관리

여러 매장을 운영하는 카페에서 Excel로 관리하던 **근무시간 기록, 주휴수당 계산, 시급 변경 이력**을 웹으로 옮긴 서비스입니다.
알바생이 근무를 입력하면 매니저가 승인하고, 사장님이 매장별 월 급여를 계산·확정·지급 처리합니다.

- 기간: 2026.08 ~ (개인 프로젝트)
- 역할: 기획, DB 설계, 프론트엔드, Supabase(RLS·RPC) 전부
- 설계 과정: [velog — React와 Supabase로 만드는 아르바이트 급여 관리 웹 서비스](https://velog.io/@sol2559/React%EC%99%80-Supabase%EB%A1%9C-%EB%A7%8C%EB%93%9C%EB%8A%94-%EC%95%84%EB%A5%B4%EB%B0%94%EC%9D%B4%ED%8A%B8-%EA%B8%89%EC%97%AC-%EA%B4%80%EB%A6%AC-%EC%9B%B9-%EC%84%9C%EB%B9%84%EC%8A%A4)

## 데모

**데모: https://salary-calculation.eunsol1882.workers.dev** (Cloudflare Workers + Supabase)

가상의 매장 2곳과 구성원 3명, 2026년 11~12월 근무 기록이 들어 있는 데모 전용 DB입니다. 실제 매장·직원 정보는 없습니다.

| 역할 | 이메일 | 둘러볼 곳 |
| --- | --- | --- |
| 사장님 | owner@example.com | 매장 2곳 대시보드, 11월 급여(지급 완료), 검토 완료 근무표 |
| 매니저 | manager@example.com | 승인 대기 4건 승인·반려, 12월 급여 계산 |
| 알바생 | staff1@example.com | 근무 달력(승인·대기·임시저장), 12월 시급 인상 반영된 예상 급여 |
| 알바생 | staff2@example.com | 반려된 근무 1건 수정 후 재제출, 주 15시간 미만이라 주휴수당 없음 |

비밀번호는 네 계정 모두 `1234!!`입니다. 누구나 데이터를 바꿀 수 있는 공용 데모라, 화면이 다르게 보이면 데모 DB를 다시 시드합니다. 첫 접속 때는 무료 플랜 DB가 깨어나느라 몇 초 걸릴 수 있습니다.

| 사장님 · 검토 완료 근무표 | 사장님 · 11월 급여(지급 완료) |
| --- | --- |
| ![사장님 근무표](docs/screenshots/01-owner-schedule.jpg) | ![사장님 급여](docs/screenshots/02-owner-payroll.jpg) |
| **매니저 · 근무 검토** | **알바생 · 근무 달력** |
| ![매니저 근무 검토](docs/screenshots/03-manager-review.jpg) | ![알바생 근무 달력](docs/screenshots/04-employee-calendar.jpg) |

## 역할별 기능

| 역할 | 할 수 있는 일 |
| --- | --- |
| 알바생 | 참여 코드로 매장 가입, 근무 달력에 출퇴근 입력(임시저장 → 월 단위 제출), 승인 후 수정요청, 주휴시간·예상 급여·대기/반려 기록 확인 |
| 매니저 | 초대 코드로 담당 매장 배정, 제출된 근무 승인/사유와 함께 반려, 승인된 근무 수정·삭제(이력 보존), 담당 매장 직원·급여 조회 |
| 사장님 | 매장 생성·운영시간 설정, 구성원·시급 관리(이력으로 누적), 검토 완료 근무표와 변경 이력 확인, 월 급여 계산 → 확정 → 지급 완료 |

근무 상태가 바뀌는 흐름은 [docs/work-review-flow.md](docs/work-review-flow.md)에 정리했습니다.

## 아키텍처

```mermaid
flowchart LR
  U[Browser] --> W["web<br/>React 19 · TypeScript · Vite<br/>TanStack Query · Tailwind v4"]
  W -->|supabase-js + 사용자 JWT| A[Supabase Auth]
  W -->|테이블 조회 · RPC 호출| P[("PostgreSQL<br/>RLS 정책 · plpgsql RPC · 트리거")]
```

별도 API 서버 없이, **권한과 상태 규칙을 DB에 둡니다.**

- 모든 테이블에 RLS를 걸고, `is_store_owner`, `is_store_manager`, `can_review_member` 같은 헬퍼 함수로 "자기 매장 데이터만" 보이게 합니다.
- 근무 승인, 시급 설정, 급여 계산처럼 여러 테이블을 함께 바꾸는 작업은 클라이언트가 직접 쓰지 않고 RPC(`review_work_change_request`, `set_wage`, `calculate_payroll`, `manager_edit_approved_work` 등) 한 번으로 처리합니다.
- 상태 전이(임시저장 → 제출 → 승인/반려, 계산 → 확정 → 지급)는 트리거(`guard_employee_work_record`, `guard_payroll_status_transition`, `guard_confirmed_payroll`)가 막아서, 화면을 거치지 않은 요청도 규칙을 어길 수 없습니다.
- `service_role` 키는 쓰지 않습니다. 브라우저에는 공개용 anon 키만 있고, 모든 요청은 로그인한 사용자의 JWT로 RLS를 통과해야 합니다.

## 급여 계산 규칙

| 항목 | 규칙 |
| --- | --- |
| 주휴 발생 조건 | 주 근무 900분(15시간) 이상 |
| 주휴 환산 | 주 근무시간 ÷ 5, 최대 8시간 |
| 월 경계 | 두 달에 걸친 주는 시간을 자르지 않고 합산, 그 주가 **끝나는 날짜의 달**에만 주휴수당 귀속 |
| 입사·퇴사 주 | 재직 기간 안의 날짜만 합산해 판정 |
| 적용 시급 | 기본급은 근무일 시급, 주휴는 그 주 마지막 근무일 시급 (시급 이력 기준) |
| 금액 | 원 단위, 계산 단위마다 절사 |

확정 금액은 DB의 `calculate_payroll` RPC가 계산하고, 프론트의 `payrollCalc.ts`는 같은 규칙으로 "예상 급여" 미리보기를 보여 줍니다. 자세한 근거는 [docs/설계문서.md](docs/설계문서.md) §5에 있습니다.

승인된 근무를 수정·삭제하면 **근무 변경, 이력 저장, 관련 급여 재계산을 한 트랜잭션**으로 처리합니다. 이미 지급 완료된 급여에 영향을 주는 변경은 통째로 거절합니다.

## 데이터 모델

`profiles`, `stores`, `store_members`, `wage_history`, `work_records`, `work_record_change_requests`, `work_record_history`, `weekly_summaries`, `payrolls`, `holidays`, `store_manager_invites` — 관계도는 [docs/erd.mermaid](docs/erd.mermaid).

마이그레이션은 기능 단위로 나눠 `supabase/migrations/0001`~`0019`에 순서대로 쌓았습니다. 개발 중 발견한 문제(월 경계 주휴수당 계산 오류 등)도 기존 파일을 고치지 않고 새 마이그레이션으로 수정했습니다.

## 테스트

**프론트 단위 테스트**

```bash
cd web
npm test           # 단위 테스트 58개 (Node test runner + tsx)
npm run typecheck  # 타입 검사
npm run build      # 프로덕션 빌드
```

급여 계산(주휴 환산, 시급 이력 적용, 월 경계, 입사·퇴사 주, 절사, 매장별 주 시작 요일, 멱등성), 근무 입력 검증, 근무 상태 표시, 최저임금, 비밀번호 규칙, 인증 오류 메시지를 테스트합니다.

**DB 권한 점검**

- [`supabase/seed/demo_seed.sql`](supabase/seed/demo_seed.sql)은 데이터를 직접 넣지 않고, 단계마다 해당 사용자의 JWT로 `authenticated` 역할이 되어 앱과 같은 RPC·쿼리를 호출합니다. 매장 생성 → 초대 코드로 참여 → 시급 설정 → 근무 입력·제출 → 승인·반려 → 급여 계산·확정·지급이 RLS와 상태 전이 트리거를 모두 통과해야 끝까지 실행됩니다.
- [`supabase/tests/permission_checks.sql`](supabase/tests/permission_checks.sql)은 시드 이후 막혀야 하는 동작 11가지(다른 직원 기록 조회, 본인 근무 승인, 본인 시급 변경, 매니저의 급여 확정, 지급 완료 달의 근무 삭제 등)를 각 역할로 시도해 모두 거절되는지 확인하고 rollback 합니다.
- 11월 급여 결과(주 22시간 근무자 주휴 17.6시간, 주 10시간 근무자 주휴 0시간 등)는 손으로 계산한 값과 일치합니다.

## 실행 방법

1. Supabase 프로젝트를 만들고, SQL Editor에서 `supabase/migrations/0001_init.sql`부터 번호 순서대로 실행합니다.
   데모 데이터가 필요하면 Authentication에서 `demo_seed.sql` 상단에 적힌 4개 계정을 만든 뒤 시드와 권한 점검을 차례로 실행합니다.
2. 환경변수를 설정합니다.
   ```bash
   cd web
   cp .env.example .env   # VITE_SUPABASE_URL, VITE_SUPABASE_ANON_KEY 입력
   npm install
   npm run dev            # http://localhost:5173
   ```
3. 배포(Cloudflare Workers): Workers 및 Pages → 애플리케이션 생성 → Git 리포지토리에서 연결. 루트 디렉터리 `web`, 빌드 명령 `npm run build`, 배포 명령 `npx wrangler deploy`, 빌드 변수에 `VITE_SUPABASE_URL`·`VITE_SUPABASE_ANON_KEY` 등록. `web/wrangler.jsonc`가 `dist`를 정적 자산으로 올리고 SPA 경로를 `index.html`로 돌려줍니다. Supabase Authentication → URL Configuration에 배포 주소를 추가합니다.

## 디렉터리 구조

```
├─ docs/                    설계문서, ERD, 근무 검토 흐름
├─ supabase/migrations/     스키마 · RLS · RPC · 트리거 (0001~0019)
├─ supabase/seed/           데모 데이터 (실제 사용자 흐름 그대로 실행)
├─ supabase/tests/          역할별 권한 점검 SQL
└─ web/src/
   ├─ features/             도메인 로직과 테스트 (payroll, workRecords, wages, stores, auth, holidays)
   ├─ pages/                auth, onboarding, employee, manager, owner
   ├─ components/           레이아웃, 라우트 가드, 공통 UI(결재 도장 등)
   └─ lib/                  Supabase 클라이언트, 날짜 유틸
```

## 남은 일

- 권한 점검 SQL을 CI(GitHub Actions + Postgres)에서 자동 실행
- 동시 수정 충돌, 월말 근무 수정 시 다음 달 급여 재계산 등 [docs/work-review-flow.md](docs/work-review-flow.md)의 나머지 확인 항목을 점검 스크립트에 추가
- 번들 분할(현재 메인 번들 약 610KB)로 초기 로딩 개선
- 근무표 이미지 업로드(OCR) 기능 설계 검토
