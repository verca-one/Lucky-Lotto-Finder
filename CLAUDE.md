# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

# 복권명당 프로젝트 작업 지침

## 최우선 원칙 — 기존 크롤링 시스템 절대 보호

기존 크롤링 시스템은 **수정 금지 영역**이다. 새로운 기능이 기존 크롤링에 영향을 주어서는 안 된다.

1. 기존 크롤링 코드 수정·삭제·교체 금지.
2. 기존 API 호출 방식, URL, 세션, 인증, 헤더, 파싱 방식 변경 금지.
3. 기존 크롤링 실행 주기, 스케줄러, 자동화 작업 변경 금지.
4. 기존 크롤링 DB 스키마, 저장 경로, 데이터 구조 변경 금지.
5. 기존 크롤링의 동작을 우회하거나 새로운 수집 방식으로 대체하지 말 것.
6. 기존 크롤링 파일에 신규 기능을 끼워 넣지 말 것.
7. 기존 크롤링을 테스트 목적으로도 임의 실행하지 말 것.
8. 기존 크롤링 결과를 삭제하거나 재수집하거나 덮어쓰지 말 것.

### 절대 금지 — 당첨판매점 크롤링 · 당첨번호 크롤링 (2026-11-20 사용자 지시)

무슨 일이 있어도 당첨판매점 크롤링과 당첨번호 크롤링은 건드리지 않는다. 코드 · 워크플로 · 실행 일정 · 실행 자체 모두.
문제가 보여도 고치지 말고 **보고만** 한다. 다른 기능을 고치다가 이쪽이 수정 대상에 들어가면 즉시 멈추고 보고한다.
예외 하나 (2026-12-14 사용자 승인): 관리자 '수집 현황' 상자의 [수동 실행] — 앱이 `crawl_run_requests` 에 요청을 넣으면 `research_request_poll.py` 가 기존 수집 워크플로를 **그대로 한 번** dispatch 한다(같은 종류 60분에 한 번). 크롤러 코드 · 일정 · 표는 여전히 손대지 않는다.
- 당첨판매점: `lotto_verca_crawler.py`, `lotto_verca_uploader.py`, `recalculate_*.py`, `update_stats_home.py`,
  `verify_crawl_result.py`, `crawl_log_writer.py`, `.github/workflows/crawl-*.yml`
- 당첨번호: `lotto_verca_winning_numbers.py`, `lotto_numbers_collector.py`, `pension_numbers_collector.py`,
  `.github/workflows/collect-lotto-numbers.yml`, `.github/workflows/collect-pension-numbers.yml`

### 보호 대상 파일
- 루트 `*.py` 전체 (`lotto_verca_crawler.py`, `lotto_verca_winning_numbers.py`, `lotto_verca_uploader.py`,
  `lotto_verca_geocoder.py`, `recalculate_badges.py`, `recalculate_store_counts.py`, `update_stats_home.py`,
  `verify_crawl_result.py`, `crawl_log_writer.py`, `lotto_winning_upload.py`, `crawl_lotto_stores_*.py`,
  `*upload_to_supabase.py`, `supabase_config.py` 등)
- `.github/workflows/crawl-*.yml`
- `gooddear/data/crawling/`
- 크롤러가 쓰는 Supabase 테이블: `lottery_stores`, `winning_history`, `lotto_winning_numbers`,
  `pension_winning_numbers`, `crawl_logs`, `round_crawl_status`, `store_badges`, `lottery_rounds`

## PC에서 동행복권 접속 금지 (2026-10-11)

- 이 PC(로컬)에서 동행복권(dhlottery.co.kr)에 접속하는 작업을 하지 않는다. 수집기·probe·curl·테스트 스크립트 모두 포함.
- 로컬에서는 DB에 이미 저장된 데이터(`research_prize_stats` 등)만 사용한다.
- 서버(GitHub Actions)·휴대폰 앱에서의 접속은 이 금지 대상이 아니다. 단 기존 크롤링 시스템은 위 보호 원칙을 따른다.
- `research_prize_stats_collector.py` 는 GitHub Actions 환경이 아니면 수집을 거부한다(`--upload-only` 만 허용).

## 신규 연구 기능 개발 원칙 (추첨예측·구매예측·판매점 분석 등)

- 기존 DB에 이미 저장된 데이터를 **읽기 전용**으로 활용한다.
- 기존 크롤링과 독립된 별도 파일·모듈에서만 개발한다.
- 필요한 데이터가 기존 DB에 없으면 **'데이터 미확보'**로 보고한다. 추정값을 실제 측정값처럼 저장하지 않는다.
- 추가 데이터 수집이 필요하면 목적과 수집 방법을 먼저 보고하고 **승인을 기다린다**.
- 외부 사이트 접속, 신규 크롤러 생성 및 실행(임시 probe 스크립트 포함)도 **사전 승인 없이 진행하지 않는다**.
- 기존 크롤링과 연결된 코드가 수정 대상에 포함되면 즉시 작업을 멈추고 보고한다.

## 기타
- API 키·비밀키 값은 채팅에 출력하지 않는다. 환경변수는 이름만 확인한다.
- 기존 엔진(Number/Store/Joint/MND)과 기존 추천번호 결과는 삭제·임의 변경하지 않는다.
- **비인기 추천조합(②, `popularity_pick`, `research_popularity*.py`)** — 2026-11-24 '절대 수정 금지'였으나 2026-12-20 사용자가 '비인기 고치는 장치 붙여'로 풀었다. 고치는 길은 `research_popularity_evolve.py` 하나뿐: 맞힌 개수가 아니라 '인기도 예측(log R4)이 맞았나'(회차마다 그 전까지 배운 모델의 순위 상관)로 채점하고, 인기도 모델 설정(특징 · 릿지)만 바꾼다. 두 구간(1001~1128 · 1129~) 되짚기 + 실전 16회차 관문을 통과해야 pop-1.x 로 올린다(기록 `research_results(popularity_evolve)`, `research_popularity.py --publish` 가 그 'current' 설정으로 학습 · 등록). 번호 고르는 규칙(하위 5% · 겹침 · 시드)과 등록된 결과는 그대로. 버전을 찾는 곳(앱 `kHitGroups` · `number_popularity.dart` · `research_debrief_worker` · `research_set_review`)은 pop-1.x 아무거나(가장 높은 버전).

---

## 저장소 구성

- `flutter_app/` — 실제 앱(복권명당, 패키지 `com.luckylotto.finder`). 일반 모드 + 관리자 모드(브리핑 · 연구소 · 엔진). 대부분의 작업은 여기.
- 루트 `research_*.py` — 연구 워커. GitHub Actions(`research-*.yml`)에서만 저장한다. 크롤러(`lotto_verca_*.py` 등, 보호 대상)와 별개.
- 루트 `research_vNN_*.sql` · `rpa_*.sql` — Supabase 스키마. 사용자가 Supabase SQL 편집기에서 직접 실행한다(자동 적용 없음). 새 테이블이 필요하면 SQL 파일을 만들고 실행을 요청한다.
- 루트 Next.js(`package.json`, `pages/`)는 별도 웹.

## 데이터 흐름 (여러 파일을 봐야 보이는 큰 그림)

```
크롤러(crawl-*.yml, 보호) → lotto_winning_numbers · lottery_stores · winning_history …
수집기(collect-*.yml) → 당첨번호 / Research Worker → research_prize_stats(당첨자 수)
        ↓ 읽기 전용
연구 워커(research-*.yml) → research_results(분석) · research_predictions(사전 등록 장부)
        ↓ 읽기 전용
앱 — 저장본만 표시. 앱은 연구 계산·저장을 하지 않는다. 쓰기는 요청 테이블 insert 뿐
     (research_engine_requests: 엔진 바로 시작 · research_weekly_requests: 예전 '토요일 최종본 지금 반영' — 2026-11-25 부터 앱에서 요청하지 않음)
```

- **사전 등록 장부** `research_predictions` (algorithm · version · target_round, 마감 전 등록 후 고정): `official_final fr-1.0`(①엔진) · `popularity_pick pop-1.0`(②비인기) · `purchase_prediction pp-0.x`(③구매예측) · `hypothesis_track ht-1.0`(④제미나이 가설). `ht-1.0-sat`(토요일 최종본)은 1251회까지의 과거 기록 — 새로 만들지 않는다.
- **⑤ 안겹침 추천번호** (2026-12-05 사용자 구상, `no_overlap no-1.1`, `research_no_overlap.py`): 사용자 알고리즘(`lotto-algorithm.js` — 그대로 둠, `tools/lotto_algo_cli.js` 로 부름) 후보 3만 개 중 계수 점수 하위권을 빼고, ② (no-1.1 부터) ④ 제미나이 · ② 비인기가 덜 쓴 번호 먼저 → ② 인기도 점수(읽어 쓰기만)가 낮은 순으로 서로 번호가 안 겹치는 5세트(30개 번호) — 사는 15세트(④②⑤) 한 판에서 당첨되는 주를 늘림(1253회 구성 29.7% → 31.5%). ④(화) · ②(수 0시) 등록 뒤 research-engine publish 에서 사전 등록 · 고정 (④ 가 없으면 24시간 더 기다린 뒤 ② 만 보고). no-1.0(1253회 · ⑤ 안에서만 안 겹침)은 기록. **no-1.2(2026-12-15)**: 본 브리핑 번호가 삼안엔진 + 안겹침 10세트(앱 `briefing_ten_card.kTenBase` ↔ 서버 `research_no_overlap.COUNCIL` — 뮤즈 3 · 지피티 3 · 클로드 2 · 안겹침 2, 성적이 우연 아래인 엔진 몫은 안겹침으로)로 바뀌어, ④② 대신 삼안엔진이 덜 쓴 번호로 채우고 월요일 삼안엔진 등록 뒤 바로 뽑는다. 1 · 2등 확률은 어떤 5세트든 같고(되짚기에서 번호를 맞히는 힘은 우연 수준), 키우는 것은 '한 장이라도 5등 이상'(11.4% → 11.9%)과 당첨 시 몫뿐 — '확률이 높다'고 쓰지 않는다. 앱 `NoOverlapCard` · `kHitGroups` ↔ 서버 `research_debrief_worker.GROUPS` 같이 바꿀 것.
- **삼안엔진 = 회의 엔진 ⑥ 뮤즈 · ⑦ 지피티 · ⑧ 클로드** (2026-12-15, `research_council.py` · 앱 관리자 메뉴 `admin_three_eyes_screen.dart`, `council_claude claude-2` = 끝수 흐름 + 궁합): AI 회의(`lotto_council/` — 여러 AI가 낸 `predict(history)` 를 `verify.py` 로 전 회차 채점)에서 각 AI 의 관점을 대표하는 안(`council_muse muse-2` 보너스 역전 · `council_gpt gpt-1` 공백 기간 재등장 — 엔진은 그 AI 고유 관점을 대표, 남의 관점을 빌린 안은 쓰지 않음)을 **함수 그대로 고정**해 월요일 공개 뒤 사전 등록하고 매주 판정한다. 함수를 고치려면 새 버전으로. 브리핑의 살 번호에는 넣지 않고 당첨 확인 · 회차 검증에서만 채점 (앱 `kHitGroups` ↔ 서버 `research_debrief_worker.GROUPS`).
- **삼안엔진 발전 — 제미나이는 엔진의 조수** (2026-12-15, `research_council_evolve.py` · `research-council.yml` 일 · 월): 엔진마다 회차당 한 번, 후보가 없으면 제미나이에게 그 엔진의 관점(`lotto_council/state.ENGINES` — 관점 밖으로 못 나감) 안에서 고친 `predict` 를 받아 안전 실행기(`lotto_council/sandbox.py` — 코드 검사 · 비밀키 없는 따로 띄운 과정 · 시간 제한)로 두 구간(51~300회 · 301회~)에 맞춰 보고, **두 구간 모두 지금 버전보다 좋아야** 후보가 된다. 후보는 `algorithm + '_cand'` 로 지금 버전과 나란히 등록되고, **실전 16회차** 뒤 세트당 맞은 개수가 지금 버전 이상이면 새 버전으로 올린다(아니면 버림). 기록은 `research_results(council_evolve)`, 앱 삼안엔진 화면의 '발전 기록'. 이 두 관문 없이 버전을 올리지 않는다.
- **본 브리핑 번호 = 공식 · 비인기 · 구매예측 · 제미나이 · 뮤즈 각 5세트 = 25세트** (2026-12-20 사용자 지시 — 앱 `briefing_buy_card.kBuyGroups` · `buyCounts`). **나머지는 없앰**: 지피티 · 클로드 엔진 등록 중단(`research_council.py` 는 뮤즈만 · 조수도 뮤즈만), 안겹침 · 반대로세트 등록 중단(research-engine 단계 삭제). 코드 · 지난 기록 · 채점은 남김. 아래 '지난 구성' · 안겹침 · 반대로 · 삼안엔진 지피티/클로드 설명은 기록으로만.
- (지난 구성) **본 브리핑 번호 = 비인기 · 삼안엔진 · 제미나이, 1만~1만 5천 원** (2026-12-16 사용자 지시 — 위 '10세트(삼안 + 안겹침)' 구성을 대체): 몫은 서버 `research_council.allocation` 이 회차마다 정해 `research_results(briefing_alloc)` 에 한 번 저장 — 같은 날 사용자가 금액을 다시 정함(1256회부터) — 기본 비인기 4 · 뮤즈 5(고정 — AI 회의 전 회차 채점 1위) · 지피티 1 · 클로드 1 · 제미나이 1 · 반대로 3 = 15세트, 최근 8회차 성적이 우연(세트당 0.80개)을 넘는 쪽에 더해(비인기 5 · 지피티/클로드 중 하나 2 · 제미나이 2 · 반대로 5) 최대 20세트. '1만~1만 5천 원'은 이 값으로 대체. **삼안엔진은 몫만큼만 번호를 등록**한다(다 5개씩 만들어 두지 않음 — 엔진 성적 · 후보 비교는 함수를 그 회차들에 그대로 대어 계산). 앱 `briefing_buy_card.dart` 는 몫대로 등록본 앞에서부터 보여 주기만. 안겹침(⑤)은 브리핑에서 뺌(서버 등록 · 채점은 계속). 삼안엔진 화면은 엔진마다 부속 다섯 탭(번호 · 알고리즘 · 근거 · 채점 · 연구소).
- **안 쓰는 세트의 처리** (2026-12-16 사용자 승인 · 1001~1254회 재료 대조 뒤): 예전 가설 트랙(ht-1.0) 5세트 = 반대로세트의 재료(공유 번호에서 그 번호를 뺌 · rv-1.3) / 공식 ① · 구매예측 ③ = 제미나이 자료(그대로) / 번호 엔진 · 무작위 대조군 = 그대로 / **안겹침 ⑤ = 반대로세트의 재료**(같은 날 사용자 결정 — 등록은 계속, 브리핑에는 안 나옴 · '선택 안 된 번호' 한 자리를 안겹침이 고른 번호에서 · rv-1.4).
- **반대로세트** (2026-12-16 사용자 구상, `reverse_set rv-1.6`, `research_reverse.py`): rv-1.6(1256회부터 · 2026-12-20 사용자 승인): 재료 규칙 ① 가설 트랙 빼기 · ② 안겹침 먼저를 최근 16회차 성적으로 켜고 끔 — 회차마다 뺀/남긴/먼저 쓴/나머지 번호를 `research_results(reverse_rules)`에 적고(꺼져 있어도), 16회차가 모이면 뺀 공유 번호가 더 나왔으면 ① 끔 · 먼저 쓴 번호가 덜 나왔으면 ② 끔, 나아지면 다시 켬. rv-1.5(1255회 다시 뽑기부터 — `REDO_ROUNDS` 로 1255회만 몫 · 반대로를 한 번 다시): 나눠 담기 — 선택 안 된 번호를 세트마다 돌아가며 한 번씩만(안겹침이 고른 번호 먼저), 남는 자리는 가장 덜 쓰인 번호로, 반대로세트끼리는 공유 번호 말고 안 겹침(아래 '5세트를 무작위로'는 이 방식으로 대체). rv-1.4(1256회부터): '선택 안 된 번호' 자리 중 한 자리는 안겹침(no_overlap) 5세트가 고른 번호에서(없으면 무작위). rv-1.3(1256회부터): 공유 번호 중 예전 가설 트랙(ht-1.0)이 고른 번호는 뺌(다 빠지면 그대로) — 대조에서 가설 트랙도 고른 공유 번호 11.8% · 안 고른 것 14.8% 출현, 210가지 중 하나라 매주 채점으로 지켜봄. 본 브리핑에서 사는 세트(비인기 · 삼안엔진 · 제미나이, 몫만큼)의 세 묶음 모두에 나온 '공유 번호'(없는 주에만 두 묶음 이상 · rv-1.0 = 1255회는 아무 2세트 겹침) 1~2개 + 어디에도 안 나온 번호로 5세트(모자라면 한 번만 쓰인 번호를 빌림 · 회차 번호로 난수 고정). 수요일 비인기 등록 뒤 research-engine publish 에서 사전 등록 · 고정(제미나이가 수요일에도 없으면 목요일부터 빼고 만듦). 몫(기본 3 · 좋으면 5세트)만큼만 만들고 브리핑 합계에 들어간다. 맞히는 힘은 우연 수준 — '확률이 높다'고 쓰지 않는다. 앱 `kHitGroups` ↔ 서버 `research_debrief_worker.GROUPS` 짝.
- **한 주 일정 = 일~금** (2026-12-16, 앱 `kAiWeekPlan` · `AiDeptStatus.weekStart` 일요일 0시 KST · `targetRound` 달력 계산): 일 삼안엔진 조수 / 월 번호 공개(삼안엔진 등록 · ①③) / 화 제미나이 7183 · 복기 / 수 비인기(0시) · 전략기획부 / 목 스피또 / 금 연금 / 토 추첨. 화~금 제미나이 몫은 서버 `research_ai_week.PLAN` 그대로.
- **요일별 뽑기** (2026-12-03 사용자 지시): ④ 제미나이(7183, `7183-1.1`)는 화요일 17시 KST · ② 비인기는 수요일 0시 KST 에 뽑아 그때 사전 등록 (`research_release.draw_at_utc` · `A7183_DRAW_H` · `POP_DRAW_H` ↔ 앱 `popularityAtUtc`). ① · ③ 은 월요일 그대로. 비인기는 뽑는 요일만 바꿈(규칙 · 시드 그대로라 번호는 같음).
- **추천번호는 월요일 최초 생성본으로 확정** (2026-11-25 사용자 정책): 토요일에 다시 뽑거나 덮어쓰지 않는다. 주중에 생긴 가설 · 복기 규칙은 다음 회차부터. 다시 만들어야 하면 덮어쓰지 말고 별도 버전으로 저장. 알고리즘은 확률이 높아진다는 근거 없이 바꾸지 않는다(진단 먼저 → 승인 후 수정).
- **회차 흐름(KST)**: 토 20:35 추첨 → 당첨번호·판매점 수집 → 월 0시 다음 회차 번호 공개(`research_release.RELEASE_DAYS = 2`, 앱 `RecommendRelease`) → 매일 17시 전략 (토 08:00 에는 가설 공장 · 판매점 가설 · 복기만 최신으로, 번호는 그대로).
- **워크플로 역할**
  - `research-engine.yml` (2시간마다 gate): `research_pipeline_gate.py` 준비 판단 → Dart 엔진을 `flutter test tool/server/research_pipeline_test.dart` 로 헤드리스 실행 → publish(공식 등록 · 비인기 · 복기 · 가설 트랙 · 회차 검증 · 월요일 취합 · 공개 요약).
  - `research-worker.yml` (Crawl Lotto 직후): 당첨자 수 수집 · 지역 연구 · 지방장 238명(`research_agent_worker.py`).
  - `research-strategy.yml` (매일 17시): AI 브리핑전담부서(`research_set_review.py`, 제미나이) → AI 전략기획부(`research_strategy_ai.py`) → 가설 공장 → 판매점 가설 → 가설 트랙 → 연금 · 스피또.
    제미나이 몫은 요일로 나눠 돈다(`research_ai_week.py` PLAN ↔ 앱 `ai_dept_status.dart` `kAiWeekPlan` — 같이 바꿀 것): 화 7183 · 복기 / 수 전략기획부 / 목 스피또 / 금 연금 (2026-12-05 연금은 목요일 추첨 · 발표 뒤 금요일로) / 월 · 토 · 일은 자동 실행 없음. 화~금 17:05 KST 부터 2시간마다 다음 날 05:05 까지 시도(밀린 날 것부터 한 번에 하루치 · 이미 됐으면 건너뜀 · 재시도 실행은 제미나이 단계만), push 로는 안 돈다. 연구소 › AI 부서: 단계별 [재시도] = 그 몫만(`research_ai_requests.parts`), 위 ↻ = 이번 주 실패 · 빠진 몫 모두 (`research_request_poll.py` 가 대기 요청을 한 번의 실행으로 묶음). 제미나이가 못 답한 주에 대신 쓴 답은 파일로 넣는다(사용자 지시가 있을 때만): 7183 = `research_7183_manual_dream.json`(target_round 가 같을 때만), 전략 · 연금 · 스피또 = `research_ai_manual.json`(valid_until 전까지만) — 저장본 · 앱에는 'Claude 대행'으로 표시된다.
  - `research-weekly.yml` (토 08:00): 가설 공장 · 판매점 가설 · 추천번호 복기만. `research_hypothesis_track.py --final` · `research_weekly_digest.py --stage sat|preview` 는 코드만 남아 있고 호출하지 않는다.
  - `research-request-poll.yml` (10분마다): 앱 요청 테이블을 보고 engine / weekly 워크플로를 실행.
  - `research-7183.yml` (매일 18:30, 제미나이는 회차당 1번): **7183 에이전트**(`research_7183.py`) — 사용자 구상 '법칙 생태계'. 세는 쪽(법칙 식 · 조수의 숫자 패턴 · 채점)은 서버 계산, 꿈꾸는 쪽(추리 · 새 순환 · 믿는 법칙 · 연구 노트)은 제미나이. `research_results(agent_7183)` 에 회차당 1건. 계산 규칙(a7183-1.1, 1253회부터): 같은 회차 · 같은 자리의 법칙은 대표 하나만 채점 · 번호에 실리는 힘은 방식의 성적이 우연을 넘은 만큼만(좁음 아님, 순환은 등록 뒤 성적) · 이어받기 표. a7183-1.2(1255회부터, `THEME_FROM`): 기본 값에 '회차 테마수'(사용자 메모 — 2~22 중 첫째 번호 + k×n 이 가장 많이 맞는 k, 보너스 뺌) 추가 → 7381 순환 · 주기도 테마수에 자동으로 대어짐. 같은 1255회부터(`POP_FROM`) 번호 5세트는 법칙 점수가 같은 조합끼리 ② 인기도 모델(읽기만)로 덜 사는 조합 먼저(`top_sets` tie) — 법칙 점수는 그대로, 몫만 키움. 사람이 확인한 발견은 `research_7183_reference.md` 맨 아래에 한 줄씩 더한다 — 서버가 매주 제미나이 자료 끝에 참고자료로 붙이고, 지난 회차 추리 본문 · 연구 노트 · 순환 성적도 다음 회차로 넘어간다(뭐든지 참고해서 발전할 요소로 — 2026-11-26 사용자 지시). 채점은 '다음 회차 적중' 하나이고 우연 기대(그 회차 상황에서 무작위 조합이 예상을 만족하는 비율)와 나란히 본다. 번호 5세트는 월요일 공개 뒤 첫 실행에서 `research_predictions(hypothesis_track · 7183-1.0)` 에 한 번 등록하고 고정 — **브리핑의 제미나이 추천번호(④) 자리를 대체**한다 (2026-12-02부터 ① 공식 · ③ 구매예측 등록본 10세트를 제미나이 자료에 넣고 숫자 힘으로 조합 — `ref_weights`, 제미나이가 고른 `ref_numbers` 는 더 큰 힘. ①③ 등록 전이면 월요일 공개 뒤 18시간까지 추리를 미룸)(앱 `Agent7183Card`, 조수의 황금 숫자 상자 포함). 예전 가설 트랙(ht-1.0)은 계속 돌지만 번호는 브리핑에 나오지 않고 가설 명당 5곳만 쓴다.
- **연금 · 스피또 = '살 곳 + 살 것'** (2026-11-30): 연금 용지는 번호가 찍혀 진열돼 있어 `research_pension.py` `buy` 가 명당 상위 5곳 + 조 2개 + 끝 1 · 2자리만 추천하고 회차마다 채점(실전 · 제미나이 아이디어 · 빈도 규칙, 우연과 나란히). 제미나이는 연금 몫(금)에서 목록 밖의 구매 아이디어(`buy_ideas` — 관점 · 생각 · 조 · 끝자리 · 판매점)를 직접 창조하고 첫 아이디어가 주력. 관점은 수학적 · 과학적 · 우연적 · 행운적 · 확률적 · 패턴적 + 필요하면 스스로 끌어옴, 두세 개를 이어 씀. 스피또는 당첨점 추리에 판매점 예측 되짚기(`check`) · 지난 추천 적중(`watch`)을 붙여 제미나이 자료로 돌려준다. 되짚기상 조 · 끝자리는 우연 수준, 판매점은 상위 10곳이 1등의 1% 안팎.
- **번호 · 살 곳은 제미나이 추리를 통해서만** (2026-12-01 사용자 지시): 제미나이가 답하지 못하면 계산값으로 대신 내지 않는다 — 7183 ④ 번호는 `sets_status = waiting_ai` 로 두고 마감 전 다음 실행에서 다시(제미나이가 믿는 법칙을 고르면 서버가 그 법칙에 힘을 실어 5세트를 뽑음), 연금 `buy.status = waiting_ai`(빈도 규칙은 채점 비교용으로만), 스피또 추리 source = rule 이면 앱이 살 회차 · 판매점을 숨긴다.
- **GitHub 예약 실행은 믿을 수 없다** (2026-12-01): cron 이 6~9시간 밀리거나 빠진다(11/30 월 17:05 연구 전략 안 돎 · '10분마다' 요청 확인이 실제 6~9시간). PC 는 쓰지 않는다(사용자 지시) — `research-keeper.yml` 지킴이가 Actions 안에서 10분마다 `tools/research_keeper.py` 로 제때 안 돈 연구 워크플로만 dispatch 하고, 약 5시간 40분 뒤 다음 지킴이를 스스로 띄운다(예비 cron 3시간마다 · 공개 저장소라 무료). research-strategy 는 입력 `slot`(full = 17:05 전체 · retry = 제미나이 재시도)로 예약 실행처럼 돈다. 크롤링 · 수집 워크플로는 다루지 않는다.
- **"성공"으로 찍혀도 막힐 수 있다**: 대부분 단계가 `continue-on-error`. 당첨자 수가 비면 가설 트랙 · 비인기가 조용히 대기한다. 앱 브리핑의 '제미나이 · 연구 흐름 경고' 상자(`PipelineAlertReport`)가 이를 드러낸다.

## 반드시 짝으로 바꿔야 하는 규칙 (앱 ↔ 서버)

회차 검증(`research_debrief_worker.py`)은 브리핑이 보여준 것을 서버에서 **재현**해서 채점한다. 한쪽만 바꾸면 채점이 어긋난다.
- 브리핑 '이번 주 엔진 추천 명당': 앱 `master_briefing_service.dart` `selectAgentPicks` · `hitAgentPicks`(`kHitRuleFrom`) ↔ 서버 `briefing_picks` · `hit_picks`(`HIT_RULE_FROM`).
- 회차별 등록본 고르기: 앱 `briefing_hit_check.dart` `pickRegistration`(`kHitGroups` prefer) ↔ 서버 `research_set_review.pick`(`AREAS`) ↔ `research_debrief_worker.pick_reg`. ④ 자리는 7183 에이전트 등록본(`hypothesis_track 7183-1.0`)이 있으면 그것을 먼저 고른다 — 세 곳을 같이 바꿀 것.
- 1등 기록 준비 판단: `research_pipeline_gate.need_first` ↔ `research_agent_worker.ready_latest`.
- 엔진 공개 요일: `research_release.RELEASE_DAYS` ↔ 앱 `recommend_release.dart`.

## 앱 구조 핵심

- 관리자 브리핑: `lib/screens/admin_screen.dart` `BriefingDetailScreen` — '회차 상황판'(상단 보고 묶음) + '본 브리핑'(`MasterBriefingSection` → 지방장 연구 → 엔진 복기). 자동 새로고침 없음(앱바 ↻ 만), 탭은 keep-alive.
- 연구 서비스: `lib/services/research/` (저장본 읽기 모델 · 리포지토리). 연구소 메뉴 순서는 `admin_research_lab_screen.dart` `kResearchLabEntries`.
- 광고: `lib/services/ad_service.dart` — debug 빌드는 `kDebugMode` 로 Google 테스트 광고 ID, 관리자 폰은 광고 안 받음. 실광고 노출로 AdMob 무효 트래픽 제한을 받은 적 있으니 유지.
- **로그인 = 프로필 아이디** (설정에서 저장한 SharedPreferences `userId`). 관리자 모드(`isAdmin`)는 별개의 폰 안 표시 — 서버 쪽 관리자 인증은 없다.
  로그인 · 로그아웃은 `loginNotifier`(`lib/services/favorites_notifier.dart`)로 홈 · 지역 · 주변 화면에 바로 반영한다.
- **판매점 카드**는 홈 · 지역 · 주변 모두 `RankingStoreCard` — 순위 배지 아래 승인 사진 · 카메라(`onPhotoTap`, 로그인 시만), 맨 아래 줄 [산 번호 QR](`onQrTap`).
  `showStoreDetailPopup`(store_detail_popup.dart)은 **어디서도 열리지 않는 화면**이다. 기능을 거기 달지 말 것.
- **구입한 기록** (즐겨찾기 › 나의 번호): 폰 안 `my_purchases` 에만 저장. 로또 용지 QR 은 폰 안에서 글자만 해석(`parseLottoQr`, 동행복권 접속 없음).
  추천 메뉴의 '저장한 번호'(`my_lotto_numbers`)와 따로다. 당첨번호가 들어오면 등수를 자동으로 맞춰 본다.
- **판매점 사진**: 사용자(로그인) 올리기 → '승인 대기' → 관리자 메뉴 '판매점 사진 승인'에서 승인한 것만 표시(로그인 무관).
  표 · 함수 `store_photos.sql` · `store_photos_delete.sql`. 승인 · 목록 · 삭제는 서버 함수 + **승인 키**(DB `store_photo_admin` 에만, 앱 · 채팅에 쓰지 않음).
  삭제는 목록에서만 지우고 Storage 파일은 남긴다(앱에 파일 삭제 권한을 열지 않으려고).

## 명령어

```bash
# 앱 (flutter_app/ 에서)
flutter test                                              # 전체
flutter test test/widgets/briefing_desk_test.dart         # 파일 하나
flutter test test/widgets/x_test.dart --plain-name "이름 일부"   # 테스트 하나
flutter analyze lib/screens/admin_screen.dart             # 바꾼 파일만 (기존 경고 다수)
flutter build apk --debug

# 폰 설치 — adb 는 PATH 에 없음 (PowerShell)
& "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe" install -r build\app\outputs\flutter-apk\app-debug.apk

# 서버 워크플로 수동 실행 (루트에서)
python tools/run_workflow.py research-strategy.yml
```

- 커밋은 전체 테스트 통과일 때만: `flutter test 2>&1 | tail -1 | tee /dev/stderr | grep -q "All tests passed" && git commit ...` (`tail` 만 쓰면 실패해도 커밋된다).
- 연구 워커를 로컬에서 돌릴 땐 `--dry-run` 만 (저장은 `GITHUB_ACTIONS=true` 에서만). 읽기용 접속값은 `supabase_config._FALLBACK_URL` / `_FALLBACK_KEY` 를 환경변수로 넘겨 쓰고 값은 출력하지 않는다.
- 폰에는 debug 서명 앱이 깔려 있다. `INSTALL_FAILED_UPDATE_INCOMPATIBLE` 이면 사용자에게 앱 삭제를 요청한다(`adb uninstall` 은 막혀 있음).
- 푸쉬는 Claude 가 한다 (2026-11-29 사용자 지시). 테스트 통과 · 커밋 뒤 `git push origin main` 까지 하고, 올라간 커밋을 보고한다. 사용자의 미커밋 파일은 여전히 커밋 · 푸쉬하지 않는다.
- Bash heredoc 으로 큰 Python 패치를 넘기면 따옴표 때문에 깨진다 → 패치 스크립트를 파일로 써서 실행한다.
  CRLF 파일(`pubspec.yaml` 등)은 읽을 때 줄바꿈을 바꾸면 파일 전체가 바뀐 것처럼 보이니, 바이트로 읽고 원래 줄바꿈으로 되돌려 쓴다.
- `pubspec.yaml` 의 `version:` 줄은 사용자가 스토어 올릴 때 직접 바꾼다(미커밋 유지). 의존성 · 에셋을 추가하면 그 hunk 만 골라 커밋한다:
  `git diff pubspec.yaml` 에서 `+version:` hunk 를 뺀 패치를 만들어 `git apply --cached`.
- 폰 상태 확인(디버그 빌드만): `adb shell run-as com.luckylotto.finder cat shared_prefs/FlutterSharedPreferences.xml` — 값은 출력하지 말고 있음/길이만.
- `supabase_config.py` 는 커밋하지 않는다(미추적 유지). 사용자의 미커밋 수정분(크롤러 · `pubspec.yaml` · 미추적 SQL/로그 등)은 건드리지도 커밋하지도 않는다.
