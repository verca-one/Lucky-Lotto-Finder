# -*- coding: utf-8 -*-
"""회의 엔진 = 삼안엔진 (뮤즈 · 지피티 · 클로드) — 2026-12-15 AI 회의(lotto_council)에서 나온 두 안을 '그대로 고정'해 매주 사전 등록 · 서버 전용 저장

  ⑥ 뮤즈 엔진  council_muse · muse-2 — 보너스 역전 (lotto_council/proposals/muse_2_보너스_역전_단순.py)
  ⑦ 지피티 엔진 council_gpt · gpt-1  — 생존분석: 미출현 기간별 재등장 확률 (…/gpt_1_공백기간_재등장.py)
엔진은 그 AI 의 관점을 대표한다 (2026-12-15 사용자 지시) — 지피티 2안은 뮤즈의 보너스 관점을 빌린 것이라, 지피티 고유 관점인 1안을 쓴다.
처음 함수 파일은 고치지 않는다. 버전은 조수(제미나이)가 낸 안이 두 구간 채점 + 실전 후보 16회차를 통과할 때만 올라간다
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


def number_stats(draws):
    """번호별 근거 재료 (세 엔진 공통) — draws = [[n1..n6, bonus], ...]. 삼안엔진 화면의 '번호별 근거' 표에 씀"""
    n, cap = len(draws), 20
    bonus_cnt, main_cnt, with_prev, last = [0] * 46, [0] * 46, [0] * 46, {}
    hits, totals = [0] * (cap + 1), [0] * (cap + 1)
    pb = draws[-1][6]
    for t, d in enumerate(draws):
        for x, prev in last.items():
            totals[min(t - prev - 1, cap)] += 1
        for x in d[:6]:
            if x in last:
                hits[min(t - last[x] - 1, cap)] += 1
            last[x] = t
            main_cnt[x] += 1
            if pb in d[:6] and x != pb:
                with_prev[x] += 1
        bonus_cnt[d[6]] += 1
    ends = [0] * 10
    for d in draws[-10:]:
        for x in d[:6]:
            ends[x % 10] += 1
    out = {}
    for x in range(1, 46):
        gap = n - last[x] - 1 if x in last else n
        g = min(gap, cap)
        out[x] = {"bonus": bonus_cnt[x], "main": main_cnt[x], "with_prev_bonus": with_prev[x], "gap": gap,
                  "gap_rate": round(hits[g] / totals[g], 4) if totals[g] else None, "end10": ends[x % 10]}
    return out, pb


def detail_payload(ver, sets, draws, backtest):
    """엔진 한 회차의 상세 — 고정수 · 번호별 근거 · 되짚기 (순수 함수)"""
    st, pb = number_stats(draws)
    use = {}
    for s_ in sets:
        for x in s_:
            use[x] = use.get(x, 0) + 1
    return {"version": ver, "sets": sets, "prev_bonus": pb, "core": sorted(x for x, c in use.items() if c == len(sets)),
            "numbers": [dict(st[x], n=x, used=use[x]) for x in sorted(use, key=lambda x: (-use[x], x))],
            "backtest": backtest}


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
    def save_detail(algo, ver, sets, code):
        """삼안엔진 화면용 상세 (회차당 한 번) — 번호별 근거 · 고정수 · 그 버전의 두 구간 되짚기"""
        if dry_run or get("research_results", {"select": "id", "research_type": "eq.council_detail", "model_version": f"eq.{algo}",
                                               "target_round": f"eq.{target}", "limit": "1"}):
            return
        try:
            bt = sandbox.run(code, "backtest", draws, [[a, len(draws) if b is None else b] for a, b in S.SPANS])["spans"]
            bt = [{"avg": round(x["avg"], 4), "ge3": x["ge3"], "sets": x["sets"]} for x in bt]
        except Exception as e:
            print(f"{target}회 {algo} — 되짚기 실패(상세는 번호 근거만): {str(e)[:120]}")
            bt = []
        db.upsert("research_results", [{"research_type": "council_detail", "model_version": algo, "training_end_round": w["round"],
                                        "target_round": target, "payload": detail_payload(ver, sets, draws, bt)}],
                  on_conflict="research_type,model_version,training_end_round,target_round")

    for algo, ver, code in jobs:
        reg = get("research_predictions", {"select": "sets,version", "algorithm": f"eq.{algo}", "target_round": f"eq.{target}"})
        if reg:
            print(f"{target}회 {algo} — 이미 등록: " + " / ".join(" ".join(map(str, s)) for s in reg[0]["sets"]))
            save_detail(algo, reg[0]["version"], reg[0]["sets"], code)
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
        if status == "등록":
            save_detail(algo, ver, sets, code)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--publish", action="store_true")
    ap.add_argument("--dry-run", action="store_true")
    a = ap.parse_args()
    S.selfcheck()
    _d = [[1, 2, 3, 4, 5, 6, 7], [7, 8, 9, 10, 11, 12, 1], [1, 7, 20, 21, 22, 23, 9]]
    _st, _pb = number_stats(_d)
    assert _pb == 9 and _st[7]["bonus"] == 1 and _st[1]["main"] == 2 and _st[1]["gap"] == 0 and _st[2]["gap"] == 2 and _st[7]["end10"] == 2
    _p = detail_payload("v", [[1, 2, 3, 4, 5, 6], [1, 2, 3, 7, 8, 9]], _d, [])
    assert _p["core"] == [1, 2, 3] and _p["numbers"][0]["used"] == 2 and len(_p["numbers"]) == 9
    url, key = os.environ.get("SUPABASE_URL"), os.environ.get("SUPABASE_KEY")
    if not url or not key:
        sys.exit("SUPABASE_URL / SUPABASE_KEY 환경변수가 필요합니다")
    if not a.dry_run and os.environ.get("GITHUB_ACTIONS") != "true":
        sys.exit("저장은 서버(GitHub Actions)에서만 합니다. 로컬은 --dry-run 만 허용")
    publish(url, key, a.dry_run)


if __name__ == "__main__":
    main()
