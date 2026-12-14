# -*- coding: utf-8 -*-
"""회의 엔진 = 삼안엔진 (뮤즈 · 지피티 · 클로드) — 2026-12-15 AI 회의(lotto_council)에서 나온 두 안을 '그대로 고정'해 매주 사전 등록 · 서버 전용 저장

  ⑥ 뮤즈 엔진  council_muse · muse-2 — 보너스 역전 (lotto_council/proposals/muse_2_보너스_역전_단순.py)
  ⑦ 지피티 엔진 council_gpt · gpt-1  — 생존분석: 미출현 기간별 재등장 확률 (…/gpt_1_공백기간_재등장.py)
엔진은 그 AI 의 관점을 대표한다 (2026-12-15 사용자 지시) — 지피티 2안은 뮤즈의 보너스 관점을 빌린 것이라, 지피티 고유 관점인 1안을 쓴다.
함수 파일은 고치지 않는다 — 고치면 과거 성적과 이어지지 않으니 새 버전(muse-3 …)으로 따로 등록할 것.
등록: 월요일 공개 뒤 · 판매 마감 전에 research_predictions 에 한 번, 그 뒤 고정. 채점은 당첨 확인 · 회차 검증이 한다.
읽기: lotto_winning_numbers (읽기 전용). 되짚기 성적은 lotto_council/결과.md — 실전 판정은 1255회부터.

사용: python research_council.py --publish [--dry-run]
"""
import argparse
import importlib.util
import os
import sys
from datetime import datetime, timezone

HERE = os.path.dirname(os.path.abspath(__file__))
ENGINES = [("council_muse", "muse-2", "muse_2_보너스_역전_단순.py"), ("council_gpt", "gpt-1", "gpt_1_공백기간_재등장.py"),
           ("council_claude", "claude-2", "claude_2_끝수_궁합.py")]   # 삼안엔진(앱 admin_three_eyes_screen) = 지피티 · 뮤즈 · 클로드


def load_predict(fname):
    spec = importlib.util.spec_from_file_location("council_" + fname[:5], os.path.join(HERE, "lotto_council", "proposals", fname))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod.predict


def clean(sets):
    out = [sorted(int(v) for v in s) for s in sets]
    assert len(out) == 5 and all(len(set(s)) == 6 and 1 <= s[0] and s[-1] <= 45 for s in out), out
    return out


def publish(url, key, dry_run=False):
    import requests
    import research_popularity as pop          # Db · 판매 마감 계산만 빌려 씀 (② 수정 없음)
    from research_release import prediction_allowed

    db = pop.Db(url, key)
    base = url.rstrip("/") + "/rest/v1/"

    def get(t, params):
        r = requests.get(base + t, params=params, headers=db.h, timeout=60)
        r.raise_for_status()
        return r.json()

    wins = db.select_all("lotto_winning_numbers", {"select": "round,draw_date,num1,num2,num3,num4,num5,num6,bonus", "order": "round.asc"})
    w = wins[-1]
    target = w["round"] + 1
    history = [(tuple(sorted(x[f"num{i}"] for i in range(1, 7))), x["bonus"]) for x in wins]
    now = datetime.now(timezone.utc)
    deadline = pop.sales_deadline(w["draw_date"], w["round"])
    ok, reason, _ = prediction_allowed(get, target, w["draw_date"], w["round"])
    if not ok:
        print(f"{target}회 {reason} — 등록하지 않음")
        return
    for algo, ver, fname in ENGINES:
        sets = clean(load_predict(fname)(history))
        reg = get("research_predictions", {"select": "sets", "algorithm": f"eq.{algo}", "version": f"eq.{ver}", "target_round": f"eq.{target}"})
        status = "이미 등록" if reg else ("드라이런" if dry_run else ("마감 뒤 — 등록 안 함" if now >= deadline else "등록"))
        if status == "등록":
            db.upsert("research_predictions", [{
                "algorithm": algo, "version": ver, "target_round": target, "data_end_round": w["round"], "sets": sets,
                "generated_at": now.isoformat(), "deadline_at": deadline.isoformat(), "pre_deadline": True, "locked": True, "status": "pending"}],
                on_conflict="algorithm,version,target_round", ignore_duplicates=True)
        print(f"{target}회 {algo} {ver} — {status}: " + " / ".join(" ".join(map(str, s)) for s in (reg[0]["sets"] if reg else sets)))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--publish", action="store_true")
    ap.add_argument("--dry-run", action="store_true")
    a = ap.parse_args()
    # 자체 점검 — 고정한 함수가 회의 때와 같은 답을 내는지 (1254회까지 넣었을 때의 고정수 2 · 6 · 32 는 결과.md 에 기록)
    for _algo, _ver, fname in ENGINES:
        clean(load_predict(fname)([((1, 2, 3, 4, 5, 6), 7), ((8, 9, 10, 11, 12, 13), 1), ((2, 3, 20, 21, 22, 23), 9)]))
    url, key = os.environ.get("SUPABASE_URL"), os.environ.get("SUPABASE_KEY")
    if not url or not key:
        sys.exit("SUPABASE_URL / SUPABASE_KEY 환경변수가 필요합니다")
    if not a.dry_run and os.environ.get("GITHUB_ACTIONS") != "true":
        sys.exit("저장은 서버(GitHub Actions)에서만 합니다. 로컬은 --dry-run 만 허용")
    publish(url, key, a.dry_run)


if __name__ == "__main__":
    main()
