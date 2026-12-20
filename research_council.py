# -*- coding: utf-8 -*-
"""회의 엔진 = 삼안엔진 (뮤즈 · 지피티 · 클로드) — 2026-12-15 AI 회의(lotto_council)에서 나온 두 안을 '그대로 고정'해 매주 사전 등록 · 서버 전용 저장

  ⑥ 뮤즈 엔진  council_muse · muse-2 — 보너스 역전 (lotto_council/proposals/muse_2_보너스_역전_단순.py)
  ⑦ 지피티 엔진 council_gpt · gpt-1  — 생존분석: 미출현 기간별 재등장 확률 (…/gpt_1_공백기간_재등장.py)
엔진은 그 AI 의 관점을 대표한다 (2026-12-15 사용자 지시) — 지피티 2안은 뮤즈의 보너스 관점을 빌린 것이라, 지피티 고유 관점인 1안을 쓴다.
처음 함수 파일은 고치지 않는다. 버전은 조수(제미나이)가 낸 안이 두 구간 채점 + 실전 후보 16회차를 통과할 때만 올라간다
(research_council_evolve.py · lotto_council/state.py). 후보는 등록하지 않는다 — 함수가 고정돼 있어 그 뒤 회차에 그대로 대어 보면 된다(발전 워커가 계산).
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


def detail_payload(ver, sets, draws, backtest, code=""):
    """엔진 한 회차의 상세 — 고정수 · 번호별 근거 · 되짚기 (순수 함수)"""
    st, pb = number_stats(draws)
    use = {}
    for s_ in sets:
        for x in s_:
            use[x] = use.get(x, 0) + 1
    return {"version": ver, "sets": sets, "prev_bonus": pb, "core": sorted(x for x, c in use.items() if c == len(sets) and len(sets) > 1),
            "numbers": [dict(st[x], n=x, used=use[x]) for x in sorted(use, key=lambda x: (-use[x], x))],
            "backtest": backtest, "code": code}   # code = 그 버전의 함수 원문 (연구소 '알고리즘' 구역)


# ── 본 브리핑 몫 (2026-12-16 사용자 지시) — 비인기 · 삼안엔진 · 제미나이, 1만 원(10세트)에서 성적이 좋으면 1만 5천 원(15세트)까지
#   기본: 비인기 4 · 삼안엔진 4(뮤즈 2 · 지피티 1 · 클로드 1) · 제미나이 2 = 10세트. 최근 성적이 우연(세트당 0.80개)을 넘는 쪽에 세트를 더 준다.
#   뮤즈를 더 세게 (2026-12-16 사용자 지시): AI 회의 전 회차 채점에서 뮤즈가 가장 좋았다(301회~ 0.853 · 51~300회 0.847, 나머지 0.79~0.81).
#   최근 8회차는 표본이 작아 흔들리므로 뮤즈의 기본 몫은 긴 기록으로 준다. 이미 저장된 회차의 몫은 그대로(다음 회차부터).
#   삼안엔진은 정해진 수만큼만 번호를 만든다 (다 5개씩 만들어 두지 않음). 앱 briefing_buy_card 가 이 몫을 그대로 읽는다.
ALLOC_RECENT = 8       # 최근 몇 회차 성적을 보나
ALLOC_MIN = 4          # 이만큼 채점된 회차가 있어야 '좋다'고 본다
CHANCE = 0.8
REDO_ROUNDS = {1255}                 # 2026-12-16 사용자 지시 — 이 회차만 새 기준(뮤즈 5 · 제미나이 1~2 · 반대로 3~5)으로 몫을 한 번 다시 정함 (예전 몫은 payload.prev)
LEAD, LEAD_SETS = "council_muse", 5  # 뮤즈는 늘 5세트 (전 회차 채점 1위 · 2026-12-16 사용자 지시 — 성적에 따라 바뀌지 않음)


def good(rec):
    """rec = (채점 회차 수, 세트당 맞은 개수)"""
    return rec[0] >= ALLOC_MIN and rec[1] > CHANCE


def allocation(pop_rec, hyp_rec, eng_recs, rev_rec=(0, 0.0)):
    """→ {popularity, hypothesis, reverse, council: {엔진: 세트 수}, total, reasons} (순수 함수). eng_recs = {엔진 key: rec}"""
    def why(name, rec, n):
        return f"{name} {n}세트 — " + ("아직 채점 기록이 적음" if rec[0] < ALLOC_MIN else f"최근 {rec[0]}회차 세트당 {rec[1]:.2f}개 (우연 {CHANCE:.2f})")
    pop, hyp, rev = (5 if good(pop_rec) else 4), (2 if good(hyp_rec) else 1), (5 if good(rev_rec) else 3)   # 반대로세트는 몫만큼만 만든다 (research_reverse.py)
    council = {k: (LEAD_SETS if k == LEAD else 1) for k in eng_recs}
    for k in sorted((k for k in eng_recs if k != LEAD and good(eng_recs[k])), key=lambda k: -eng_recs[k][1])[:1]:
        council[k] += 1
    names = {e[0]: e[3] for e in S.ENGINES}
    return {"popularity": pop, "hypothesis": hyp, "reverse": rev, "council": council, "total": pop + hyp + rev + sum(council.values()),
            "reasons": [why("비인기", pop_rec, pop), why("제미나이", hyp_rec, hyp)] + [why(names.get(k, k) + " 엔진", eng_recs[k], council[k]) for k in council]
                       + [why("반대로", rev_rec, rev)]}


def reg_record(regs, wins, pick):
    """등록본의 최근 성적 — pick(행) 이 참인 등록 중 추첨된 최근 ALLOC_RECENT 회차: (회차 수, 세트당 맞은 개수)"""
    by = {}
    for r in regs:
        if pick(r) and r["target_round"] in wins:
            by[r["target_round"]] = r          # 같은 회차는 나중 것(최신 버전)
    hits = sets = 0
    last = sorted(by)[-ALLOC_RECENT:]
    for t in last:
        for s_ in by[t]["sets"]:
            hits += len(set(s_) & wins[t])
            sets += 1
    return len(last), (hits / sets if sets else 0.0)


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
    states = S.load_states(get)   # 지금 버전 (발전 기록에서 — research_council_evolve.py)
    # 이번 회차 몫 — 한 번 정하면 고정 (등록 세트 수와 어긋나지 않게)
    old = get("research_results", {"select": "payload", "research_type": "eq.briefing_alloc", "target_round": f"eq.{target}", "limit": "1"})
    redo = bool(old) and target in REDO_ROUNDS and not old[0]["payload"].get("redo")
    if old and not redo:
        alloc = old[0]["payload"]
    else:
        win_sets = {x["round"]: set(d[:6]) for x, d in zip(wins, draws)}
        regs = get("research_predictions", {"select": "algorithm,version,target_round,sets,generated_at", "order": "generated_at.asc", "limit": "3000",
                                            "algorithm": "in.(popularity_pick,hypothesis_track,reverse_set)", "target_round": f"gte.{target - 30}"})
        eng = {}
        for key_, *_ in S.ENGINES:   # 엔진은 지금 함수를 최근 회차에 그대로 대어 본 성적 (5세트 기준 — 한두 세트로는 운이 너무 큼)
            try:
                b = sandbox.run(states[key_]["cur_code"], "backtest", draws, [[len(draws) - ALLOC_RECENT, len(draws)]])["spans"][0]
                eng[key_] = (ALLOC_RECENT, b["avg"])
            except Exception as e:
                print(f"{key_} 최근 성적 계산 실패: {str(e)[:120]}")
                eng[key_] = (0, 0.0)
        alloc = allocation(reg_record(regs, win_sets, lambda r: r["algorithm"] == "popularity_pick"),
                           reg_record(regs, win_sets, lambda r: r["algorithm"] == "hypothesis_track" and str(r["version"]).startswith("7183")), eng,
                           reg_record(regs, win_sets, lambda r: r["algorithm"] == "reverse_set"))
        if redo:
            alloc.update(redo=True, prev=old[0]["payload"])
        print(f"{target}회 몫{' (다시 정함)' if redo else ''} — {alloc['total']}세트: " + " / ".join(alloc["reasons"]))
        if not dry_run:
            db.upsert("research_results", [{"research_type": "briefing_alloc", "model_version": "ba-1.0", "training_end_round": w["round"],
                                            "target_round": target, "payload": alloc}],
                      on_conflict="research_type,model_version,training_end_round,target_round")
    # 2026-12-20 사용자 지시 — 본 브리핑은 공식 · 비인기 · 구매예측 · 제미나이 · 뮤즈 각 5세트, 나머지는 없앰: 삼안엔진은 뮤즈만 5세트 등록 (지피티 · 클로드 등록 중단 · 지난 기록은 그대로)
    jobs = [(key_, states[key_]["cur_ver"], states[key_]["cur_code"], LEAD_SETS) for key_, *_ in S.ENGINES if key_ == LEAD]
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
                                        "target_round": target, "payload": detail_payload(ver, sets, draws, bt, code)}],
                  on_conflict="research_type,model_version,training_end_round,target_round")

    for algo, ver, code, n_sets in jobs:
        reg = get("research_predictions", {"select": "sets,version", "algorithm": f"eq.{algo}", "target_round": f"eq.{target}"})
        if reg:
            print(f"{target}회 {algo} — 이미 등록: " + " / ".join(" ".join(map(str, s)) for s in reg[0]["sets"]))
            save_detail(algo, reg[0]["version"], reg[0]["sets"], code)
            continue
        try:
            sets = sandbox.run(code, "predict", draws, timeout=120)["sets"][:n_sets]   # 정해진 몫만큼만 만든다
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
    assert detail_payload("v", [[1, 2, 3, 4, 5, 6]], _d, [])["core"] == []          # 한 세트면 고정수 표시 없음
    _e = {"council_muse": (8, 0.95), "council_gpt": (8, 0.7), "council_claude": (8, 0.85)}
    _a = allocation((7, 1.33), (2, 1.0), _e)   # 비인기 좋음 · 제미나이 기록 적음 · 뮤즈 · 클로드 좋음
    assert (_a["popularity"], _a["hypothesis"], _a["reverse"], _a["council"], _a["total"]) == (5, 1, 3, {"council_muse": 5, "council_gpt": 1, "council_claude": 2}, 17), _a
    assert allocation((0, 0), (0, 0), {k: (0, 0.0) for k in _e})["total"] == 15                       # 기본 — 비인기 4 · 뮤즈 5 · 지피티 1 · 클로드 1 · 제미나이 1 · 반대로 3
    assert allocation((8, 0.9), (8, 0.9), {k: (8, 0.9) for k in _e}, (8, 0.9))["total"] == 20       # 최대 — 비인기 5 · 뮤즈 5 · 엔진 하나 2 · 하나 1 · 제미나이 2 · 반대로 5
    _w = {10: {1, 2, 3, 4, 5, 6}}
    assert reg_record([{"target_round": 10, "sets": [[1, 2, 3, 40, 41, 42]]}, {"target_round": 11, "sets": [[1, 2, 3, 4, 5, 6]]}], _w, lambda r: True) == (1, 3.0)
    url, key = os.environ.get("SUPABASE_URL"), os.environ.get("SUPABASE_KEY")
    if not url or not key:
        sys.exit("SUPABASE_URL / SUPABASE_KEY 환경변수가 필요합니다")
    if not a.dry_run and os.environ.get("GITHUB_ACTIONS") != "true":
        sys.exit("저장은 서버(GitHub Actions)에서만 합니다. 로컬은 --dry-run 만 허용")
    publish(url, key, a.dry_run)


if __name__ == "__main__":
    main()
