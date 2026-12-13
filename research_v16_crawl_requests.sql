-- ================================================================
-- research_v16_crawl_requests.sql — 앱 관리자 '수집 현황' 상자의 [수동 실행] 요청 (2026-12-14 사용자 지시 · 크롤링 보호 규칙의 예외)
-- 수집이 늦을 때 버튼을 누르면 이 표에 요청 1행이 생기고, 서버(research_request_poll.py, 10분마다)가
-- 기존 수집 워크플로를 '그대로 한 번' 실행 요청한다. 크롤러 코드 · 일정 · 크롤링 표는 건드리지 않는다.
--   lotto_numbers → collect-lotto-numbers.yml · lotto_stores → crawl-lotto.yml
--   pension_numbers → collect-pension-numbers.yml · pension_stores → crawl-pension.yml
-- 앱(anon)은 새 요청만 넣을 수 있다(수정 · 삭제 불가). 같은 종류는 서버가 60분에 한 번만 실행한다.
-- ================================================================
CREATE TABLE IF NOT EXISTS crawl_run_requests (
  id            bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  requested_at  timestamptz NOT NULL DEFAULT now(),
  kind          text        NOT NULL CHECK (kind IN ('lotto_numbers', 'lotto_stores', 'pension_numbers', 'pension_stores')),
  status        text        NOT NULL DEFAULT 'pending',   -- pending | dispatched | skipped(60분 안에 이미 실행) | failed
  dispatched_at timestamptz
);
ALTER TABLE crawl_run_requests ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "crawl_requests_read" ON crawl_run_requests;
CREATE POLICY "crawl_requests_read" ON crawl_run_requests FOR SELECT TO anon, authenticated USING (true);

DROP POLICY IF EXISTS "crawl_requests_insert" ON crawl_run_requests;
CREATE POLICY "crawl_requests_insert" ON crawl_run_requests
  FOR INSERT TO anon, authenticated WITH CHECK (status = 'pending' AND dispatched_at IS NULL);

REVOKE UPDATE, DELETE, TRUNCATE ON crawl_run_requests FROM anon, authenticated;
GRANT SELECT, INSERT ON crawl_run_requests TO anon, authenticated;
GRANT ALL ON crawl_run_requests TO service_role;

SELECT 'crawl_run_requests' AS check, count(*)::text AS value FROM crawl_run_requests;
