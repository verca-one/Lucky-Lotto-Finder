# -*- coding: utf-8 -*-
"""회의 엔진 = 삼안엔진 (뮤즈 · 지피티 · 클로드) — 2026-12-15 AI 회의(lotto_council)에서 나온 두 안을 '그대로 고정'해 매주 사전 등록 · 서버 전용 저장

  ⑥ 뮤즈 엔진  council_muse · muse-2 — 보너스 역전 (lotto_council/proposals/muse_2_보너스_역전_단순.py)
  ⑦ 지피티 엔진 council_gpt · gpt-1  — 생존분석: 미출현 기간별 재등장 확률 (…/gpt_1_공백기간_재등장.py)
엔진은 그 AI 의 관점을 대표한다 (2026-12-15 사용자 지시) — 지피티 2안은 뮤즈의 보너스 관점을 빌린 것이라, 지피티 고유 관점인 1안을 쓴다.
처음 함수 파일은 고치지 않는다. 버전은 조수(제미나이)가 낸 안이 두 구간 채점 + 실전 후보 8회차를 통과할 때만 올라간다
(research_council_evolve.py · lotto_council/state.py). 후보는 algorithm 뒤에 '_cand' 를 붙여 지금 버전과 나란히 등록한다.
등록: 월요일 공개 뒤 · 판매 마감 전에 research_predictions 에 한 번, 그 뒤 고정. 채점은 당첨 확인 · 회차 검증이 한다.
읽기: lotto_winning_numbers (읽기 전용). 되짚기 성적은 lotto_council/결과.md — 실전 판정은 1255회부터.

사용: python research_council.py --publish [--dry-run]
"""
import argparse
import os
import sys
from datetime import datetime, timezone

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "lotto_council"))
import sandbox  # noqa: E402
import state as S  # noqa: E402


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
    draws = [sorted(x[f"num{i}"] for i in range(1, 7)) + [x["bonus"]] for x in wins]
    now = datetime.now(timezone.utc)
    deadline = pop.sales_deadline(w["draw_date"], w["round"])
    ok, reason, _ = prediction_allowed(get, target, w["draw_date"], w["round"])
    if not ok:
        print(f"{target}회 {reason} — 등록하지 않음")
        return
    states = S.load_states(get)   # 지금 버전 · 후보 (발전 기록에서 — research_council_evolve.py)
    jobs = []
    for key_, _ver, _fname, _name, _view in S.ENGINES:
        st = states[key_]
        jobs.append((key_, st["cur_ver"], st["cur_code"]))
        if st["cand"] and target >= st["cand"]["from_round"]:
            jobs.append((key_ + "_cand", st["cand"]["ver"], st["cand"]["code"]))   # 후보 — 지금 버전과 나란히 채점
    for algo, ver, code in jobs:
        reg = get("research_predictions", {"select": "sets", "algorithm": f"eq.{algo}", "target_round": f"eq.{target}"})
        if reg:
            print(f"{target}회 {algo} — 이미 등록: " + " / ".join(" ".join(map(str, s)) for s in reg[0]["sets"]))
            continue
        try:
            sets = sandbox.run(code, "predict", draws, timeout=120)["sets"]
        except Exception as e:
            print(f"{target}회 {algo} {ver} — 번호를 못 냄: {str(e)[:200]}")
            continue
        status = "드라이런" if dry_run else ("마감 뒤 — 등록 안 함" if now >= deadline else "등록")
        if status == "등록":
            db.upsert("research_predictions", [{
                "algorithm": algo, "version": ver, "target_round": target, "data_end_round": w["round"], "sets": sets,
                "generated_at": now.isoformat(), "deadline_at": deadline.isoformat(), "pre_deadline": True, "locked": True, "status": "pending"}],
                on_conflict="algorithm,version,target_round", ignore_duplicates=True)
        print(f"{target}회 {algo} {ver} — {status}: " + " / ".join(" ".join(map(str, s)) for s in sets))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--publish", action="store_true")
    ap.add_argument("--dry-run", action="store_true")
    a = ap.parse_args()
    S.selfcheck()
    url, key = os.environ.get("SUPABASE_URL"), os.environ.get("SUPABASE_KEY")
    if not url or not key:
        sys.exit("SUPABASE_URL / SUPABASE_KEY 환경변수가 필요합니다")
    if not a.dry_run and os.environ.get("GITHUB_ACTIONS") != "true":
        sys.exit("저장은 서버(GitHub Actions)에서만 합니다. 로컬은 --dry-run 만 허용")
    publish(url, key, a.dry_run)


if __name__ == "__main__":
    main()
