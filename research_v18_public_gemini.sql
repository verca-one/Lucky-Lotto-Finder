-- ══════════════════════════════════════════════════════════════
-- research_v18_public_gemini.sql — 일반 사용자 공개 전용 테이블: 복권재미 '제미나이 추천번호' 2세트 (2026-12-20)
--
-- 원칙 (research_v8_public.sql 과 같음)
--  * 기존 연구 테이블은 건드리지 않는다. 새 테이블 1개만 만든다.
--  * 쓰기는 GitHub Actions 서버 Worker(research_public_worker.py)가 service_role 키로만 한다.
--  * anon / authenticated 는 공개 승인된 행만 SELECT. 쓰기는 권한 회수로 차단.
--  * 공개 행에는 번호 2세트와 회차만 (제미나이 추리 본문 · 법칙 점수 등 내부 자료 없음).
--
-- 적용: Supabase 대시보드 → SQL Editor → 이 파일 전체 붙여넣기 → Run (1회, 다시 실행해도 안전)
-- ══════════════════════════════════════════════════════════════

CREATE TABLE IF NOT EXISTS research_public_gemini (
  target_round        integer PRIMARY KEY,
  version             text    NOT NULL,          -- 원본 등록본 버전 (예: 7183-1.1)
  sets                jsonb   NOT NULL DEFAULT '[]'::jsonb,  -- [[6개], [6개]]
  registered_at       timestamptz,               -- 원본 사전 등록 시각
  is_public_approved  boolean NOT NULL DEFAULT false,
  updated_at          timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE research_public_gemini ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "public_gemini_read" ON research_public_gemini;
CREATE POLICY "public_gemini_read" ON research_public_gemini
  FOR SELECT TO anon, authenticated USING (is_public_approved);

REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON research_public_gemini FROM anon, authenticated;
GRANT SELECT ON research_public_gemini TO anon, authenticated;
GRANT ALL ON research_public_gemini TO service_role;

-- 확인용 (rowsecurity = true 가 나와야 함)
SELECT tablename, rowsecurity FROM pg_tables WHERE tablename = 'research_public_gemini';
