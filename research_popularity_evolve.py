"""비인기 고치는 장치 (2026-12-20 사용자 지시 — '비인기 고치는 장치 붙여') · 서버(GitHub Actions) 전용 저장

비인기는 당첨 확률이 아니라 '당첨됐을 때 나눠 가질 사람 수'를 줄이는 장치다. 그래서 맞힌 개수가 아니라
'인기도 예측이 맞았나'로 채점한다: 회차마다 그 회차 전까지만 배운 모델로 당첨조합의 인기도(log R4 —
4등 당첨자 수 ÷ 무작위 기대)를 미리 맞혀 보고, 실제 값과의 순위 상관(Spearman)을 본다.

고치는 것 = 인기도 모델의 설정 (쓸 특징 · 릴지 세기). 번호를 고르는 규칙(하위 5% · 겹침 제한 · 시드)은 그대로.
관문 (삼안엔진과 같은 두 관문 — 운을 좇지 않게):
  ① 되짚기: 후보가 두 구간(1001~1128회 · 1129회~최신) 모두에서 지금 설정보다 예측이 잘 맞아야 후보가 된다.
  ② 실전: 후보가 된 뒤 새로 추첨된 16회차에서도 지금 설정 이상이어야 새 버전(pop-1.1, 1.2 …)으로 올린다. 아니면 버림.
후보는 회차당 한 번만 찾는다. 기록은 research_results(popularity_evolve) — research_popularity.py --publish 가
가장 최근 기록의 'current' 설정으로 학습 · 등록한다 (기록이 없으면 pop-1.0 그대로).

사용: python research_popularity_evolve.py [--dry-run] · --selfcheck
"""

import argparse
import os
import sys
from datetime import datetime, timezone

import numpy as np

import research_popularity as pop

RESULT_TYPE = "popularity_evolve"
SPANS = [(1001, 1128), (1129, None)]   # 되짚기 두 구간 (None = 최신까지)
LIVE_ROUNDS = 16
RIDGES = (0.3, 3.0, 10.0)
BASE = {"version": "pop-1.0", "features": list(pop.FEATURES), "ridge": pop.RIDGE}


def fit_predict(X, y, Xt, ridge):
    """표준화 릿지 (research_popularity.Model 과 같은 식, 세기만 바꿈)"""
    mu, sd = X.mean(0), X.std(0) + 1e-9
    Z = (X - mu) / sd
    b0 = float(y.mean())
    w = np.linalg.solve(Z.T @ Z + ridge * np.eye(Z.shape[1]), Z.T @ (y - b0))
    return b0 + ((Xt - mu) / sd) @ w


def rolling_score(data, cfg, lo, hi=None):
    """lo~hi 회차마다 그 회차 전까지만 배운 모델로 log R4 를 미리 맞혀 본 순위 상관 (높을수록 인기도 예측이 맞음)"""
    X = np.array([[r["f"][k] for k in cfg["features"]] for r in data], float)
    y = np.log([r["R4"] for r in data])
    rounds = np.array([r["round"] for r in data])
    pred, act = [], []
    for i, t in enumerate(rounds):
        if t < lo or (hi is not None and t > hi):
            continue
        tr = rounds < t
        if tr.sum() < 200:
            continue
        pred.append(float(fit_predict(X[tr], y[tr], X[i:i + 1], cfg["ridge"])[0]))
        act.append(y[i])
    return (pop.spearman(np.array(pred), np.array(act)) if len(pred) >= 8 else None), len(pred)


def variants(cur):
    """후보 설정 — 특징 하나 빼기 · 빠진 특징 하나 다시 넣기 · 릿지 세기 바꾸기 (관점은 그대로: 사람들이 고르는 조합의 생김새)"""
    out = []
    for k in cur["features"]:
        if len(cur["features"]) > 4:
            out.append({"features": [x for x in cur["features"] if x != k], "ridge": cur["ridge"], "why": f"특징 '{k}' 빼기"})
    for k in pop.FEATURES:
        if k not in cur["features"]:
            out.append({"features": [x for x in pop.FEATURES if x in cur["features"] or x == k], "ridge": cur["ridge"], "why": f"특징 '{k}' 다시 넣기"})
    for r in RIDGES:
        if r != cur["ridge"]:
            out.append({"features": list(cur["features"]), "ridge": r, "why": f"릿지 세기 {cur['ridge']} → {r}"})
    return out


def next_version(v):
    a, b = v.split("-")[1].split(".")
    return f"pop-{a}.{int(b) + 1}"


def step(data, state, latest):
    """한 회차 진행 (순수 함수) → (새 state, 기록 한 줄)"""
    cur, cand = state["current"], state.get("candidate")
    if cand:
        live = [r for r in data if r["round"] >= cand["from_round"]]
        if len(live) < LIVE_ROUNDS:
            return state, f"후보({cand['why']}) 실전 {len(live)}/{LIVE_ROUNDS}회차 — 기다림"
        hi = live[LIVE_ROUNDS - 1]["round"]
        sc, _ = rolling_score(data, cur, cand["from_round"], hi)
        sn, _ = rolling_score(data, cand, cand["from_round"], hi)
        if sn is not None and sc is not None and sn >= sc:
            new = {"version": next_version(cur["version"]), "features": cand["features"], "ridge": cand["ridge"], "since": latest + 1}
            return {"current": new, "candidate": None}, f"승격 → {new['version']} ({cand['why']}) · 실전 {LIVE_ROUNDS}회차 상관 {sn:.3f} ≥ 지금 {sc:.3f}"
        return {"current": cur, "candidate": None}, f"후보 버림 ({cand['why']}) · 실전 상관 {sn} < 지금 {sc}"
    base = [rolling_score(data, cur, lo, hi)[0] for lo, hi in SPANS]
    best = None
    for v in variants(cur):
        s = [rolling_score(data, v, lo, hi)[0] for lo, hi in SPANS]
        if all(a is not None and b is not None and a > b for a, b in zip(s, base)):
            gain = sum(a - b for a, b in zip(s, base))
            if best is None or gain > best[0]:
                best = (gain, v, s)
    if best is None:
        return state, f"후보 없음 — 두 구간 모두 지금 설정({cur['version']}) {', '.join(f'{x:.3f}' for x in base)} 을 넘는 설정 없음"
    _, v, s = best
    cand = dict(v, from_round=latest + 1, spans=[round(x, 4) for x in s], base=[round(x, 4) for x in base])
    return {"current": cur, "candidate": cand}, f"후보 등록 ({v['why']}) · 되짚기 {', '.join(f'{x:.3f}' for x in s)} > 지금 {', '.join(f'{x:.3f}' for x in base)} · {latest + 1}회부터 실전 {LIVE_ROUNDS}회차"


def load_state(get):
    r = get("research_results", {"select": "payload,target_round", "research_type": f"eq.{RESULT_TYPE}",
                                 "order": "target_round.desc", "limit": "1"})
    return (r[0]["payload"], r[0]["target_round"]) if r else ({"current": dict(BASE), "candidate": None}, None)


def current_config(get):
    """research_popularity.py --publish 가 쓸 설정 — 기록이 없으면 pop-1.0"""
    try:
        return load_state(get)[0]["current"]
    except Exception:
        return dict(BASE)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--dry-run", action="store_true")
    ap.add_argument("--selfcheck", action="store_true")
    a = ap.parse_args()
    if a.selfcheck:
        return selfcheck()
    url, key = os.environ.get("SUPABASE_URL"), os.environ.get("SUPABASE_KEY")
    if not url or not key:
        sys.exit("SUPABASE_URL / SUPABASE_KEY 환경변수가 필요합니다")
    if not a.dry_run and os.environ.get("GITHUB_ACTIONS") != "true":
        sys.exit("저장은 서버(GitHub Actions)에서만 합니다. 로컬은 --dry-run 만 허용")
    import requests
    db = pop.Db(url, key)

    def get(t, params):
        r = requests.get(url.rstrip("/") + "/rest/v1/" + t, params=params, headers=db.h, timeout=60)
        r.raise_for_status()
        return r.json()

    data = pop.load_rounds(db)
    latest = data[-1]["round"]
    w = get("lotto_winning_numbers", {"select": "round", "order": "round.desc", "limit": "1"})[0]["round"]
    if latest != w:
        print(f"{w + 1}회 대기 — {w}회 당첨자 수 미수집 (저장된 최신 {latest}회)")
        return
    state, done = load_state(get)
    if done == latest + 1:
        print(f"{latest + 1}회 — 이미 진행함: {state.get('note', '')}")
        return
    new, note = step(data, state, latest)
    new = dict(new, note=note, at=datetime.now(timezone.utc).isoformat(), latest=latest)
    print(f"{latest + 1}회 비인기 고치는 장치 — {note} · 지금 설정 {new['current']['version']}")
    if a.dry_run:
        return
    db.upsert("research_results", [{"research_type": RESULT_TYPE, "model_version": new["current"]["version"],
                                    "training_end_round": latest, "target_round": latest + 1, "payload": new}],
              on_conflict="research_type,model_version,training_end_round,target_round")


def selfcheck():
    rng = np.random.default_rng(1)
    data = []
    for t in range(300, 1300):
        f = {k: float(rng.integers(0, 5)) for k in pop.FEATURES}
        data.append({"round": t, "f": f, "R4": float(np.exp(0.3 * f["le31"] - 0.2 * f["ge40"] + rng.normal(0, 0.3)))})
    s, n = rolling_score(data, BASE, 1001, 1010)
    assert n == 10 and s is not None
    assert next_version("pop-1.0") == "pop-1.1" and next_version("pop-1.9") == "pop-1.10"
    v = variants(BASE)
    assert len(v) == len(pop.FEATURES) + len(RIDGES) and all(len(x["features"]) == len(pop.FEATURES) - 1 for x in v[:len(pop.FEATURES)])
    # 실전 16회차가 안 찼으면 기다림 · 차면 판정
    st = {"current": dict(BASE), "candidate": dict(BASE, ridge=3.0, why="t", from_round=1290)}
    assert step(data, st, 1299)[0]["candidate"] is not None
    st2 = {"current": dict(BASE), "candidate": dict(BASE, ridge=3.0, why="t", from_round=1280)}
    out = step(data, st2, 1299)[0]
    assert out["candidate"] is None and out["current"]["version"] in ("pop-1.0", "pop-1.1")
    print("popularity evolve selfcheck ok")


if __name__ == "__main__":
    main()
