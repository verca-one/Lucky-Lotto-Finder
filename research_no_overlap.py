# -*- coding: utf-8 -*-
"""⑤ 안겹침 추천번호 (no-1.1) — 2026-12-05 사용자 구상 · 서버(GitHub Actions) 전용 저장

no-1.1 (2026-12-05 같은 날 사용자 결정): 사는 번호는 ④ 제미나이 5 + ② 비인기 5 + ⑤ 5 = 15세트 한 판이다.
  no-1.0 은 ⑤ 안에서만 안 겹쳐 ② 와 같은 번호(덜 사는 번호)에 몰렸다 — 1253회 15세트가 번호 37개만 쓰고 '한 장이라도 5등 이상'
  29.7% (따로 뽑은 15세트 30.1% 보다 낮음). ④ · ② 가 덜 쓴 번호로 채우면 31.5%.
  → ④(화) · ②(수 0시)가 등록된 뒤에 뽑고, 후보를 '④② 가 쓴 횟수 합이 적은 순 → 인기도 낮은 순'으로 본다. 나머지는 no-1.0 과 같다.
  ④ 가 수요일 0시에도 없으면 24시간 더 기다리고, 그래도 없으면 ② 만 보고 뽑는다. no-1.0 등록본(1253회)은 기록으로 남는다.

목표: 1등 · 2등 확률은 어떤 5세트든 같다(5장 값). 바꿀 수 있는 두 가지만 키운다.
  · 당첨되는 주 — 5세트가 서로 한 번호도 안 겹치면(30개 번호) '한 장이라도 5등 이상' 11.36% → 11.87%
  · 당첨 시 받는 몫 — 사람들이 덜 사는 조합일수록 나눠 가질 사람이 적다 (② 비인기 연구의 인기도 점수를 읽어서만 씀)
만드는 순서 (회차 번호로 난수 고정 — 같은 회차는 항상 같은 결과)
  1. lotto-algorithm.js(사용자 알고리즘 · 그대로)로 후보 3만 개를 채점해 점수가 하위권(MIN_SCORE 미만)이 아닌 것 = '1등 모양' 조합
  2. 인기도 모델의 학습 범위 안(특징별 1~99%)인 것만
  3. (④② 가 쓴 횟수 합이 적은 순 →) 인기도 낮은 순으로 보며 이미 고른 세트와 한 번호도 안 겹치는 것만 5세트
     (모자라면 1개 겹침까지 허용하고 그 사실을 저장)
등록: 수요일 0시(KST) 뒤 · 판매 마감 전에 research_predictions(no_overlap · no-1.1)에 한 번, 그 뒤 고정.
      최신 회차 당첨자 수(research_prize_stats)가 아직이면 기다렸다가 다음 실행에서.
읽기: lotto_winning_numbers · research_prize_stats (읽기 전용). research_popularity.py 는 불러 쓰기만 하고 고치지 않는다.
되짚기(1001~1252회 등): 번호를 맞히는 힘은 우연과 같았다 — '당첨 확률이 높다'고 표현하지 않는다.

사용: python research_no_overlap.py --publish [--dry-run]   ·   python research_no_overlap.py --selfcheck
"""

import argparse
import json
import os
import subprocess
import sys
from datetime import datetime, timezone

ALGO, VERSION, RESULT_TYPE = "no_overlap", "no-1.1", "no_overlap"
G4_WAIT_H = 24        # ④ 제미나이 등록을 수요일 0시 뒤 이 시간까지 기다림 (그 뒤엔 ② 만 보고 뽑음)
CANDS = 30000         # 후보 3만 개를 모두 받아 본다 (상위 3천 · 1만 개로는 안 겹치는 5세트가 다 안 나옴 — 1253회 시험 25 · 26개 번호)
MIN_SCORE = -0.5      # 계수 점수(표준화 합)가 이보다 낮은 후보는 뺌 = '1등 모양'에서 먼 조합 (0.0 이면 다섯째 세트가 인기 조합으로 밀림 — 1253회 시험)
ANY_WIN_PCT = 11.87   # 안 겹치는 5세트가 한 장이라도 5등 이상일 확률(%) — 겹침 없는 30개 번호 기준 정확한 값
HERE = os.path.dirname(os.path.abspath(__file__))


def candidates(draws, seed, count=CANDS):
    """사용자 알고리즘으로 채점한 상위 조합 [{numbers, score}] (점수 높은 순)"""
    out = subprocess.run(["node", os.path.join(HERE, "tools", "lotto_algo_cli.js")],
                         input=json.dumps({"draws": draws, "options": {"count": count, "maxOverlap": 6, "seed": seed}}),
                         capture_output=True, text=True, encoding="utf-8", check=True, timeout=600)
    return json.loads(out.stdout)


def pick_sets(cands, n=5):
    """cands = 인기도 낮은 순 [(번호 6개, ...)] → (5세트, 겹침 없이 채웠는가). 먼저 한 번호도 안 겹치게, 모자라면 1개 겹침까지"""
    out = []
    for limit in (0, 1):
        for c in cands:
            if len(out) == n:
                break
            if c not in out and all(len(set(c[0]) & set(o[0])) <= limit for o in out):
                out.append(c)
        if len(out) == n:
            return out, limit == 0
    return out, False


def usage(sets_list):
    """④ · ② 등록 세트들 → 번호별 쓰인 횟수 (길이 46)"""
    u = [0] * 46
    for sets in sets_list:
        for s in sets:
            for n in s:
                u[int(n)] += 1
    return u


def fill_order(cands, pops, use):
    """후보(번호 6개, 점수)를 '④② 가 쓴 횟수 합이 적은 순 → 인기도 낮은 순'으로"""
    return [c for _, _, c in sorted(((sum(use[n] for n in c[0]), p, c) for c, p in zip(cands, pops)), key=lambda x: (x[0], x[1]))]


def publish(url, key, dry_run=False):
    import numpy as np
    import requests
    import research_popularity as pop          # 읽어 쓰기만 (② 수정 금지)
    from research_release import prediction_allowed, draw_at_utc, POP_DRAW_H
    from datetime import timedelta

    db = pop.Db(url, key)
    base = url.rstrip("/") + "/rest/v1/"

    def get(t, params):
        r = requests.get(base + t, params=params, headers=db.h, timeout=60)
        r.raise_for_status()
        return r.json()

    wins = db.select_all("lotto_winning_numbers", {"select": "round,draw_date,num1,num2,num3,num4,num5,num6", "order": "round.asc"})
    w = wins[-1]
    target = w["round"] + 1
    draws = [sorted(x[f"num{i}"] for i in range(1, 7)) for x in wins]
    now = datetime.now(timezone.utc)
    deadline = pop.sales_deadline(w["draw_date"], w["round"])
    data = pop.load_rounds(db)
    if data[-1]["round"] != w["round"]:
        print(f"{target}회 대기 — {w['round']}회 당첨자 수 미수집 (저장된 최신 {data[-1]['round']}회). 저장·등록하지 않음")
        return None
    ok, reason, _ = prediction_allowed(get, target, w["draw_date"], w["round"])
    if not ok:
        print(f"{target}회 {reason} — 저장·등록하지 않음")
        return None

    # ④ · ② 가 등록된 뒤에 — 수요일 0시(KST)부터
    wed = draw_at_utc(w["draw_date"], w["round"], POP_DRAW_H)
    if wed and now < wed:
        print(f"{target}회 ⑤ 는 ④ · ② 가 나온 뒤 수요일 0시(KST)에 뽑음 — 저장·등록하지 않음")
        return None
    r2 = get("research_predictions", {"select": "sets", "algorithm": f"eq.{pop.ALGO}", "version": f"eq.{pop.VERSION}", "target_round": f"eq.{target}"})
    r4 = get("research_predictions", {"select": "sets,version", "algorithm": "eq.hypothesis_track", "version": "like.7183-*",
                                      "target_round": f"eq.{target}", "order": "generated_at.desc", "limit": "1"})
    if not r2:
        print(f"{target}회 ② 비인기 등록 대기 — 저장·등록하지 않음")
        return None
    if not r4 and wed and now < wed + timedelta(hours=G4_WAIT_H):
        print(f"{target}회 ④ 제미나이 등록 대기 (수요일 0시 뒤 {G4_WAIT_H}시간까지) — 저장·등록하지 않음")
        return None
    others = {"② 비인기": r2[0]["sets"], **({f"④ 제미나이 {r4[0]['version']}": r4[0]["sets"]} if r4 else {})}
    use = usage(others.values())

    sc = pop.Scorer(data, draws[-1], seed=pop.SEED + target)
    reg = get("research_predictions", {"select": "sets", "algorithm": f"eq.{ALGO}", "version": f"eq.{VERSION}", "target_round": f"eq.{target}"})
    registered, full = bool(reg), None
    if registered:
        sets = reg[0]["sets"]
    else:
        cs = candidates(draws, target)
        X = np.array([[pop.features(c["numbers"], sc.prev)[k] for k in pop.FEATURES] for c in cs], float)
        p = sc.model.predict(X)
        inside = np.all((X >= sc.lo) & (X <= sc.hi), axis=1)
        # 계수 점수가 하위권이 아닌 '1등 모양' 후보만 — 인기도 낮은 순
        keep = [i for i in range(len(cs)) if inside[i] and cs[i]["score"] >= MIN_SCORE]
        order = fill_order([(tuple(cs[i]["numbers"]), cs[i]["score"]) for i in keep], [float(p[i]) for i in keep], use)
        got, full = pick_sets(order)
        sets = [list(c[0]) for c in got]
    status = "registered" if registered else ("none" if len(sets) < 5 else ("pending" if now < deadline else "late"))

    if not dry_run and not registered and len(sets) == 5 and now < deadline:
        db.upsert("research_predictions", [{
            "algorithm": ALGO, "version": VERSION, "target_round": target, "data_end_round": w["round"],
            "sets": sets, "generated_at": now.isoformat(), "deadline_at": deadline.isoformat(),
            "pre_deadline": True, "locked": True, "status": "pending"}],
            on_conflict="algorithm,version,target_round", ignore_duplicates=True)
        reg = get("research_predictions", {"select": "sets", "algorithm": f"eq.{ALGO}", "version": f"eq.{VERSION}", "target_round": f"eq.{target}"})
        if reg:
            sets, status = reg[0]["sets"], "registered"

    covered = len({n for s in sets for n in s})
    payload = {
        "version": VERSION, "target_round": target, "picks": [sc.score(s) for s in sets], "picks_status": status,
        "covered": covered,                                              # 5세트가 덮는 번호 수 (안 겹치면 30)
        "any_win_pct": ANY_WIN_PCT if covered == 30 else None,
        "fills": list(others),                                           # 이 세트들이 덜 쓴 번호로 채움
        "covered_all": len({int(n) for ss in list(others.values()) + [sets] for s in ss for n in s}),   # ④②⑤ 가 함께 쓰는 번호 수 (45개 중)
        "pick_rule": f"사용자 알고리즘 후보 {CANDS:,}개 중 계수 점수 하위권 제외 · ④② 가 덜 쓴 번호 먼저 · 인기도 낮은 순 · 서로 번호가 안 겹치게 5세트 · 과거 1등 조합 제외",
        "note": "1등 · 2등 확률은 어떤 세트든 같습니다. ④ · ② 와 함께 사는 15세트에서 당첨되는 주(한 장이라도 5등 이상)를 늘리려고 덜 쓰인 번호로 채운 구성입니다.",
    }
    print(f"{target}회 ⑤ 안겹침 — {status} · 덮는 번호 {covered}개 · {' + '.join(others)} 와 함께 {payload['covered_all']}개" + ("" if full is None or full else " · 겹침 없이 못 채워 1개 겹침 허용"))
    for s in payload["picks"]:
        print("  ", " ".join(f"{n:2d}" for n in s["set"]), f"· 인기도 하위 {s['popularity_pct']}% · 몫 {s['share_vs_random']}배")
    if dry_run or status in ("none", "late") and not registered:
        return payload
    db.upsert("research_results", [{"research_type": RESULT_TYPE, "model_version": VERSION, "training_end_round": w["round"],
                                    "target_round": target, "payload": payload}],
              on_conflict="research_type,model_version,training_end_round,target_round")
    return payload


def selfcheck():
    a, b, c = (1, 2, 3, 4, 5, 6), (7, 8, 9, 10, 11, 12), (1, 13, 14, 15, 16, 17)
    five = [(tuple(range(k, k + 6)),) for k in (1, 7, 13, 19, 25)]
    got, full = pick_sets([(a,), (c,), (b,)] + five[2:] + [((31, 32, 33, 34, 35, 36),)])
    assert full and [x[0] for x in got][:2] == [a, b] and len({n for x in got for n in x[0]}) == 30   # 겹치는 c 는 건너뜀
    d = (1, 31, 32, 33, 34, 35)
    got, full = pick_sets([(a,), (b,), (c,), (d,)] + five[2:4])
    assert not full and len(got) == 5 and (d,) in got and (c,) not in got                                                 # 모자라면 1개 겹침 허용
    assert pick_sets([(a,), (a,)])[0] == [(a,)]                                                        # 같은 조합은 한 번만
    u = usage([[list(a)], [list(a), list(b)]])
    assert u[1] == 2 and u[7] == 1 and u[13] == 0
    assert fill_order([(a, 0), (b, 0), (c, 0), (five[4][0], 0)], [0.1, 0.2, 0.3, 0.9], u) == [(five[4][0], 0), (c, 0), (b, 0), (a, 0)]   # 덜 쓰인 번호 먼저
    assert fill_order([(a, 0), (a, 1)], [0.5, 0.1], u) == [(a, 1), (a, 0)]                              # 같으면 인기도 낮은 순
    print("selfcheck ok")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--publish", action="store_true")
    ap.add_argument("--dry-run", action="store_true", help="계산만, DB 쓰기 없음")
    ap.add_argument("--selfcheck", action="store_true")
    a = ap.parse_args()
    if a.selfcheck:
        return selfcheck()
    url, key = os.environ.get("SUPABASE_URL"), os.environ.get("SUPABASE_KEY")
    if not url or not key:
        sys.exit("SUPABASE_URL / SUPABASE_KEY 환경변수가 필요합니다")
    if not a.dry_run and os.environ.get("GITHUB_ACTIONS") != "true":
        sys.exit("저장은 서버(GitHub Actions)에서만 합니다. 로컬은 --dry-run 만 허용")
    publish(url, key, a.dry_run)


if __name__ == "__main__":
    main()
