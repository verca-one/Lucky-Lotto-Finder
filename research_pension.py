"""
연금복권720+ 연구 (pn-1.0) — 연금 명당 · 연금 번호 엔진 · 연금 가설 트랙 (브리핑 '연금복권' 탭 · 일반 모드 추천 '연금' 탭)

  ① 연금 명당 (지방장 방식): 연금 1·2등 판매점 기록(winning_history · pension, 13회~)을 반감기 100회로 감쇠 누적
     + 0.3 × 같은 지역 평균 → 다음 회차 1·2등 추정 비중. 전국 상위 10곳 (시·군·구당 1곳, 인터넷 판매 제외)
  ② 연금 번호 엔진: 관리자가 입력한 당첨번호(pension_winning_numbers)가 50회 이상일 때만 가동.
     최근 최대 200회 1등 번호의 자리별 숫자 빈도(+1 평활)로 6자리를 뽑고, 1등 조 빈도 순으로 조를 붙여 5장
  ③ 연금 가설 트랙: AI 전략기획부(제미나이)의 연금 가설(spec.level = pension) 중 이번 회차 조건이 참이고
     최근 최대 200회에서 방향이 맞은 것만 힘을 받아, 그 방향(합·홀수·높은 숫자·반복·첫자리·끝자리·조)의 번호 5장
     — 검증 전 '가설 기반' 예측. 실전 성적(방향 맞힘)이 쌓이면 힘이 커지고 작아진다.
  ④ 구매 가이드: 용지는 번호가 찍혀 진열돼 있으니 '어디서(명당 상위 5곳) + 조 2개 + 끝 1 · 2자리'만 추천, 회차마다 채점
  목표 회차 = 달력상 다음 추첨 회차 (매주 목요일). 추첨일 18시(KST) 이후에는 그 회차를 다시 계산하지 않는다(고정).
  모든 결과는 추정·가설이며 복권 한 장의 당첨 확률을 바꾸지 않는다 (1등 1/5,000,000).
읽기: pension_winning_numbers · winning_history · lottery_stores · strategy_* (크롤링 테이블은 읽기만)
쓰기: research_results (pension_briefing) · research_public_extra (lottery = pension, 공개 요약) — 서버(service_role)만
외부 사이트 접속 없음.

사용: python research_pension.py [--dry-run]
"""

import argparse
import json
import math
import os
import re
import sys
from collections import Counter, defaultdict
from datetime import date, datetime, timedelta, timezone

import numpy as np

import research_review_worker as R

VERSION = "pn-1.0"
RESULT_TYPE = "pension_briefing"
DAY1 = date(2020, 5, 7)
KST = timezone(timedelta(hours=9))
HALF_LIFE = 100.0
REGION_PRIOR = 0.3
ENGINE_MIN = 50
WINDOW = 200
MIN_COND = 5
W_CAP = 3.0
N_TICKETS = 5
N_STORES = 10
ONLINE = {"00000000", "001160"}

# ── 연금 가설 어휘 (AI 전략기획부가 고르는 키) ─────────────────────────
PENSION_CONDITIONS = {
    "round_odd": "홀수 회차",
    "day_odd": "추첨일이 홀수 날짜",
    "early_month": "추첨일이 1~10일",
    "first_half": "상반기(1~6월)",
    "summer": "여름(6~8월)",
    "winter": "겨울(12~2월)",
    "prev_group_high": "직전 1등 조가 4·5조",
    "prev_sum_high": "직전 1등 번호 6자리 합 27 이상",
    "prev_repeat": "직전 1등 번호에 같은 숫자 반복",
    "prev_odd_heavy": "직전 1등 번호에 홀수 4개 이상",
    "prev_first_high": "직전 1등 번호 첫자리 5~9",
}
PENSION_OUTCOMES = {
    "p_group": "1등 조 (1~5)",
    "p_sum": "1등 번호 6자리 합",
    "p_odd": "1등 번호 홀수 개수",
    "p_high": "1등 번호 5~9 숫자 개수",
    "p_repeat": "1등 번호 반복 숫자 수",
    "p_first": "1등 번호 첫자리",
    "p_last": "1등 번호 끝자리",
}
EXPECT = {"higher": "높다", "lower": "낮다"}

# ── 연금 판매점 가설 어휘 (spec.level = pension_store) ──────────────
PENSION_STORE_CONDITIONS = {
    "ps_famous": "연금 1·2등 2회 이상 나온 판매점",
    "ps_recent_52": "최근 52회 안에 연금 1·2등이 나온 판매점",
    "ps_dormant": "연금 1·2등이 있었지만 최근 100회 동안 없는 판매점",
    "ps_capital": "수도권(서울·경기·인천) 판매점",
    "ps_region_hot": "같은 시·군·구에서 최근 10회 안에 연금 1·2등",
    "ps_first_only": "연금 1등이 나온 적 있는 판매점",
}
PENSION_STORE_OUTCOMES = {"ps_next": "다음 회차 연금 1·2등"}
STORE_WINDOW = 100      # 판매점 가설 최근 검정 구간 (회차)


def pension_store_statement(spec):
    conds = [c for c in (spec.get("condition"), spec.get("condition2")) if c and c != "none"]
    more = "더 많이 나온다" if spec["expect"] == "higher" else "덜 나온다"
    return f"[연금 판매점] {' · '.join(PENSION_STORE_CONDITIONS[c] for c in conds)}에서 다음 회차 연금 1·2등이 기대보다 {more}"


def pension_store_code(spec):
    conds = sorted(c for c in (spec.get("condition"), spec.get("condition2")) if c and c != "none")
    return f"pension_store:{'+'.join(conds)}|{spec['outcome']}|{spec['expect']}"


def josa(word):
    w = re.sub(r"\s*\([^)]*\)\s*$", "", word).strip()
    ch = w[-1] if w else ""
    if "가" <= ch <= "힣":
        return "이" if (ord(ch) - 0xAC00) % 28 else "가"
    return "가"


def pension_statement(spec):
    conds = [c for c in (spec.get("condition"), spec.get("condition2")) if c and c != "none"]
    o = PENSION_OUTCOMES[spec["outcome"]]
    return f"[연금] {'이면서 '.join(PENSION_CONDITIONS[c] for c in conds)}일 때 {o}{josa(o)} {EXPECT[spec['expect']]}"


def pension_code(spec):
    conds = sorted(c for c in (spec.get("condition"), spec.get("condition2")) if c and c != "none")
    return f"pension:{'+'.join(conds)}|{spec['outcome']}|{spec['expect']}"


def draw_date(r):
    return DAY1 + timedelta(days=7 * (r - 1))


def latest_drawn(now_kst):
    r = (now_kst.date() - DAY1).days // 7 + 1
    if draw_date(r) == now_kst.date() and now_kst.hour < 20:
        r -= 1
    return r


def features(group, num):
    d = [int(c) for c in num]
    return {"p_group": group, "p_sum": sum(d), "p_odd": sum(x % 2 for x in d), "p_high": sum(x >= 5 for x in d),
            "p_repeat": 6 - len(set(d)), "p_first": d[0], "p_last": d[-1]}


def conditions_for(r, prev):
    dd = draw_date(r)
    c = {"round_odd": r % 2 == 1, "day_odd": dd.day % 2 == 1, "early_month": dd.day <= 10,
         "first_half": dd.month <= 6, "summer": dd.month in (6, 7, 8), "winter": dd.month in (12, 1, 2)}
    if prev is None:
        for k in ("prev_group_high", "prev_sum_high", "prev_repeat", "prev_odd_heavy", "prev_first_high"):
            c[k] = None
    else:
        f = features(prev["group"], prev["number"])
        c.update(prev_group_high=prev["group"] >= 4, prev_sum_high=f["p_sum"] >= 27, prev_repeat=f["p_repeat"] > 0,
                 prev_odd_heavy=f["p_odd"] >= 4, prev_first_high=f["p_first"] >= 5)
    return c


def load_numbers(db):
    rows = db.all("pension_winning_numbers", {"select": "round,winning_group,winning_number,bonus_number,draw_date",
                                              "order": "round"}, key="round")
    out = {}
    for r in rows:
        n = str(r.get("winning_number") or "").strip()
        g = r.get("winning_group")
        if re.fullmatch(r"\d{6}", n) and g in (1, 2, 3, 4, 5):
            out[int(r["round"])] = {"round": int(r["round"]), "group": int(g), "number": n}
    return out


# ── ① 연금 명당 ───────────────────────────────────────────────────
SIDO = {"서울특별시": "서울", "부산광역시": "부산", "대구광역시": "대구", "인천광역시": "인천", "광주광역시": "광주",
        "대전광역시": "대전", "울산광역시": "울산", "세종특별자치시": "세종", "경기도": "경기", "강원도": "강원",
        "강원특별자치도": "강원", "충청북도": "충북", "충청남도": "충남", "전라북도": "전북", "전북특별자치도": "전북",
        "전라남도": "전남", "경상북도": "경북", "경상남도": "경남", "제주특별자치도": "제주"}


def region_key(address, region):
    a = (address or "").split()
    if len(a) >= 2 and a[0] not in ("동행복권(dhlottery.co.kr)",):
        return f"{SIDO.get(a[0], a[0])}|{a[1]}"
    return region or "미상"


def stores_block(db, latest):
    wh = db.all("winning_history", {"select": "round,dhlottery_code,prize_tier", "lottery_type": "eq.pension",
                                    "order": "round,dhlottery_code"}, key="round")
    ev = defaultdict(list)
    per_round = Counter()
    for r in wh:
        c = r["dhlottery_code"]
        if not c or c in ONLINE or r["round"] > latest:
            continue
        ev[c].append((r["round"], r["prize_tier"]))
        per_round[r["round"]] += 1
    if not ev:
        return {"status": "판매점 기록 없음", "stores": []}
    info = {}
    codes = sorted(ev)
    for i in range(0, len(codes), 150):
        for s in db.get("lottery_stores", {"select": "dhlottery_code,store_name,address,region,first_count,second_count",
                                           "lottery_type": "eq.pension", "dhlottery_code": f"in.({','.join(codes[i:i + 150])})"}):
            info[s["dhlottery_code"]] = s
    g = 0.5 ** (1 / HALF_LIFE)
    kw = {c: sum(g ** (latest - r) for r, _ in e) for c, e in ev.items()}
    reg = {c: region_key(info.get(c, {}).get("address"), info.get(c, {}).get("region")) for c in ev}
    by_reg = defaultdict(list)
    for c, k in kw.items():
        by_reg[reg[c]].append(k)
    reg_mean = {k: sum(v) / len(v) for k, v in by_reg.items()}
    score = {c: kw[c] + REGION_PRIOR * reg_mean[reg[c]] for c in kw}
    total = sum(score.values())
    recent = [per_round.get(r, 0) for r in range(latest - 51, latest + 1)]
    lam = sum(recent) / len(recent)            # 최근 52회 회차당 1·2등 판매점 사건 수 (인터넷 제외)
    # 제미나이 연금 판매점 가설 — 최근 100회 '실제 ÷ 기대'가 가설 방향과 맞으면 그 배수를 곱한다
    hyps_used = store_hyps(db, ev, reg, latest)
    fac = {c: 1.0 for c in score}
    why = defaultdict(list)
    for k, u in enumerate(hyps_used):
        for c in u["now"]:
            if c in fac and u["factor"] > fac[c]:
                fac[c] = u["factor"]
            if c in fac:
                why[c].append(k)
    score = {c: v * fac[c] for c, v in score.items()}
    total = sum(score.values())
    out, used = [], set()
    for c in sorted(score, key=lambda x: -score[x]):
        if len(out) >= N_STORES:
            break
        if reg[c] in used and reg[c] != "미상":
            continue
        used.add(reg[c])
        s = info.get(c, {})
        rounds = sorted({r for r, _ in ev[c]}, reverse=True)
        out.append({"store_code": c, "name": s.get("store_name") or c, "address": s.get("address") or "",
                    "region": reg[c].replace("|", " "), "first": sum(t == "first" for _, t in ev[c]),
                    "second": sum(t == "second" for _, t in ev[c]), "last_round": rounds[0], "rounds": rounds[:8],
                    "share": round(score[c] / total, 6), "p_next": round(1 - math.exp(-lam * score[c] / total), 6),
                    "factor": round(fac[c], 3), "hyps": why.get(c, [])})
    return {"status": "ok", "stores": out, "events_per_round": round(lam, 3), "stores_with_events": len(ev),
            "hypotheses": [{k: u[k] for k in ("code", "statement", "status", "factor", "ratio", "n_cond", "expected")}
                           for u in hyps_used],
            "rule": f"연금 1·2등 판매점 기록 반감기 {HALF_LIFE:.0f}회 감쇠 + {REGION_PRIOR} × 지역 평균 · 인터넷 판매 제외 · 시·군·구당 1곳"}


def store_hyps(db, ev, reg, latest):
    """제미나이 연금 판매점 가설 → 최근 STORE_WINDOW 회차 검정 (회차마다 그 직전까지 정보만)"""
    try:
        dirs = {d["id"]: d for d in db.all("strategy_directions", {"select": "id,source", "order": "id"}, key="id")}
        rows = [h for h in db.all("strategy_hypotheses", {"select": "code,statement,status,spec,direction_id", "order": "code"}, key="code")
                if (h.get("spec") or {}).get("level") == "pension_store" and (dirs.get(h.get("direction_id")) or {}).get("source") == "ai"]
    except Exception:
        return []
    if not rows:
        return []
    codes = sorted(ev)
    g = 0.5 ** (1 / HALF_LIFE)
    rounds_of = {c: sorted({r for r, _ in ev[c]}) for c in codes}
    first_of = {c: sorted({r for r, t in ev[c] if t == "first"}) for c in codes}
    by_round = defaultdict(set)
    for c in codes:
        for r in rounds_of[c]:
            by_round[r].add(c)
    capital = {c: reg[c].split("|")[0] in ("서울", "경기", "인천") for c in codes}

    def cond(key, c, t):
        rs = [r for r in rounds_of[c] if r < t]
        if key == "ps_famous":
            return len(rs) >= 2
        if key == "ps_recent_52":
            return any(r >= t - 52 for r in rs)
        if key == "ps_dormant":
            return bool(rs) and not any(r >= t - 100 for r in rs)
        if key == "ps_capital":
            return capital[c]
        if key == "ps_region_hot":
            return any(reg[o] == reg[c] for r in range(t - 10, t) for o in by_round.get(r, ()) if o != c)
        if key == "ps_first_only":
            return any(r < t for r in first_of[c])
        return False

    out = []
    for h in rows:
        sp = h["spec"]
        conds = [x for x in (sp.get("condition"), sp.get("condition2")) if x and x != "none"]
        if any(x not in PENSION_STORE_CONDITIONS for x in conds):
            continue
        O = E = 0.0
        for t in range(max(14, latest - STORE_WINDOW + 1), latest + 1):
            hit = by_round.get(t, set())
            if not hit:
                continue
            w = {c: sum(g ** (t - 1 - r) for r in rounds_of[c] if r < t) + 0.05 for c in codes}
            m = [c for c in codes if all(cond(x, c, t) for x in conds)]
            tot = sum(w.values())
            E += len(hit) * sum(w[c] for c in m) / tot
            O += len(hit & set(m))
        if E < 2:
            continue
        ratio = O / E
        agree = (ratio > 1) if sp["expect"] == "higher" else (ratio < 1)
        if not agree:
            continue
        now = [c for c in codes if all(cond(x, c, latest + 1) for x in conds)]
        out.append({"code": h["code"], "statement": h["statement"], "status": h["status"], "ratio": round(ratio, 3),
                    "factor": round(min(max(ratio, 0.5), 3.0), 3), "n_cond": int(O), "expected": round(E, 2), "now": now})
    return out


# ── ② 연금 번호 엔진 ──────────────────────────────────────────────
def engine_block(nums, latest, target):
    have = sorted(r for r in nums if r <= latest)
    if len(have) < ENGINE_MIN:
        return {"status": "waiting", "have": len(have), "need": ENGINE_MIN,
                "note": f"당첨번호 {len(have)}회 입력 — {ENGINE_MIN}회부터 가동 (관리자 → 연금복권 당첨번호 입력)"}
    use = [nums[r] for r in have[-WINDOW:]]
    pos = np.ones((6, 10))
    for x in use:
        for i, ch in enumerate(x["number"]):
            pos[i, int(ch)] += 1
    pos /= pos.sum(axis=1, keepdims=True)
    gc = Counter(x["group"] for x in use)
    groups = sorted(range(1, 6), key=lambda g: (-gc.get(g, 0), g))
    rng = np.random.default_rng(20261022 + target)
    tickets, seen = [], set()
    while len(tickets) < N_TICKETS:
        n = "".join(str(rng.choice(10, p=pos[i])) for i in range(6))
        if n in seen:
            continue
        seen.add(n)
        tickets.append({"group": groups[len(tickets) % 5], "number": n})
    hot = [[int(np.argmax(pos[i]))] for i in range(6)]
    return {"status": "ok", "have": len(have), "window": [use[0]["round"], use[-1]["round"]], "tickets": tickets,
            "group_counts": {str(g): gc.get(g, 0) for g in range(1, 6)},
            "hot_digits": [h[0] for h in hot],
            "rule": "최근 최대 200회 자리별 숫자 빈도(+1 평활)로 6자리 추출 · 1등 조 빈도 순으로 조 배정"}


# ── ③ 연금 가설 트랙 ──────────────────────────────────────────────
def hypotheses(db):
    dirs = {d["id"]: d for d in db.all("strategy_directions", {"select": "id,source", "order": "id"}, key="id")}
    out = []
    for h in db.all("strategy_hypotheses", {"select": "id,code,statement,status,spec,direction_id", "order": "code"}, key="code"):
        sp = h.get("spec") or {}
        if sp.get("level") == "pension" and (dirs.get(h.get("direction_id")) or {}).get("source") == "ai":
            out.append(h)
    return out


def track_block(db, nums, latest, target, prev_payload):
    hyps = hypotheses(db)
    have = sorted(r for r in nums if r <= latest)
    if not hyps:
        return {"status": "waiting", "note": "제미나이 연금 가설이 아직 없습니다 (매일 17시 AI 전략기획부)"}
    if len(have) < ENGINE_MIN:
        return {"status": "waiting", "hypotheses_total": len(hyps),
                "note": f"연금 가설 {len(hyps)}개 대기 — 당첨번호 {len(have)}회 입력, {ENGINE_MIN}회부터 가동"}
    rows = []
    for r in have:
        rows.append({"round": r, "cond": conditions_for(r, nums.get(r - 1)), "out": features(nums[r]["group"], nums[r]["number"])})
    recent = rows[-WINDOW:]
    prev = nums.get(latest)
    tc = conditions_for(target, prev)
    rec = {k: tuple(v) for k, v in ((prev_payload or {}).get("track", {}).get("record") or {}).items()}
    # 직전 회차 채점
    scored = []
    pt = (prev_payload or {}).get("track") or {}
    if (prev_payload or {}).get("target_round") == latest and latest in nums and not pt.get("scored"):
        f = features(nums[latest]["group"], nums[latest]["number"])
        for u in pt.get("used", []):
            v, med = f.get(u["outcome"]), u.get("median")
            if v is None or med is None or v == med:
                continue
            hit = (v > med) == (u["expect"] == "higher")
            p, h = rec.get(u["code"], (0, 0))
            rec[u["code"]] = (p + 1, h + int(hit))
            scored.append({"code": u["code"], "hit": hit})
    used, skipped = [], Counter()
    for h in hyps:
        sp = h["spec"]
        conds = [c for c in (sp.get("condition"), sp.get("condition2")) if c and c != "none"]
        if any(c not in PENSION_CONDITIONS for c in conds) or sp.get("outcome") not in PENSION_OUTCOMES:
            skipped["unsupported"] += 1
            continue
        if any(tc.get(c) is None for c in conds):
            skipped["unknown"] += 1
            continue
        if not all(tc.get(c) for c in conds):
            skipped["condition_false"] += 1
            continue
        o, e = sp["outcome"], sp["expect"]
        cv = [x["out"][o] for x in recent if all(x["cond"].get(c) for c in conds)]
        ov = [x["out"][o] for x in recent if not all(x["cond"].get(c) for c in conds)]
        if len(cv) < MIN_COND or len(ov) < MIN_COND:
            skipped["small"] += 1
            continue
        se = math.sqrt(np.var(cv, ddof=1) / len(cv) + np.var(ov, ddof=1) / len(ov)) or 1e-9
        z = (np.mean(cv) - np.mean(ov)) / se * (1 if e == "higher" else -1)
        if z <= 0:
            skipped["weak"] += 1
            continue
        p, hh = rec.get(h["code"], (0, 0))
        m = (hh + 1) / (p + 2) * 2
        allv = [x["out"][o] for x in recent]
        used.append({"code": h["code"], "statement": h["statement"], "status": h["status"], "outcome": o, "expect": e,
                     "conds": conds, "z": round(float(z), 3), "w": round(float(min(z, W_CAP)), 3), "m": round(m, 3),
                     "w_eff": round(float(min(z, W_CAP) * m), 3), "median": float(np.median(allv)),
                     "n_cond": len(cv), "mean_cond": round(float(np.mean(cv)), 3), "mean_other": round(float(np.mean(ov)), 3)})
    # 번호: 무작위 후보 중 가설 방향 점수 상위 (조는 p_group 방향)
    rng = np.random.default_rng(20261023 + target)
    cand = []
    for _ in range(20000):
        g = int(rng.integers(1, 6))
        n = "".join(str(int(x)) for x in rng.integers(0, 10, 6))
        f = features(g, n)
        s = sum(u["w_eff"] * float(np.sign(f[u["outcome"]] - u["median"])) * (1 if u["expect"] == "higher" else -1) for u in used)
        cand.append((s, g, n))
    cand.sort(key=lambda x: -x[0])
    tickets, seen = [], set()
    for s, g, n in cand:
        if n in seen or any(sum(a == b for a, b in zip(n, t["number"])) >= 4 for t in tickets):
            continue
        seen.add(n)
        tickets.append({"group": g, "number": n, "score": round(s, 3)})
        if len(tickets) == N_TICKETS:
            break
    return {"status": "ok", "hypotheses_total": len(hyps), "used": used, "skipped": dict(skipped), "tickets": tickets,
            "conditions": tc, "record": {k: list(v) for k, v in rec.items()}, "scored_previous": scored,
            "rule": "제미나이 연금 가설 · 이번 회차 조건 참 · 최근 최대 200회 방향 일치 가중 × 실전 성적 배수 — 검증 전 가설 기반"}


# ── ④ 구매 가이드 (2026-11-30 사용자 지시) ─────────────────────────────
#   연금 용지는 번호가 이미 찍혀 진열돼 있다 → '어디서(당첨점 예측 상위 5곳) + 몇 조 + 끝자리'만 골라 산다.
#   조 · 끝자리 = 최근 최대 200회 빈도(+1 평활) + 제미나이 연금 가설(p_group · p_last)의 방향 — 가설 기반, 우연과 나란히 채점.
#   끝 1자리 맞으면 7등 · 끝 2자리 맞으면 6등. 2등은 조와 무관(6자리 일치), 1등만 조까지 맞아야 한다.
BUY_STORES = 5
BUY_GROUPS = 2
HYP_K = 0.2          # 가설 방향 한 단위가 빈도 점수(log)에 주는 힘
CHANCE = {"group": BUY_GROUPS / 5, "last1": 0.1, "last2": 0.02}   # 끝 2자리는 후보 2개
BT_ROUNDS = 150      # 빈도 규칙 되짚기 구간 (가설 없이 — 과거 회차의 가설 상태는 남아 있지 않음)


def _hyp_adj(used, outcome, values):
    """가설 트랙에서 힘을 받은 가설 중 outcome 에 대한 것 → 값마다 방향 점수"""
    adj = {v: 0.0 for v in values}
    why = []
    for u in used or []:
        if u.get("outcome") != outcome:
            continue
        d = 1 if u.get("expect") == "higher" else -1
        for v in values:
            adj[v] += float(u.get("w_eff") or 0) * float(np.sign(v - u["median"])) * d
        why.append(str(u.get("statement", "")).replace("[연금] ", ""))
    return adj, why


def buy_picks(use, used=None):
    """use: 과거 당첨번호 목록 (순수 함수 — 되짚기 · selfcheck 대상) → 조 2개 · 끝 1자리 · 끝 2자리 후보 2개"""
    gc = Counter(x["group"] for x in use)
    l1 = Counter(int(x["number"][-1]) for x in use)
    l10 = Counter(int(x["number"][-2]) for x in use)
    ga, gwhy = _hyp_adj(used, "p_group", range(1, 6))
    la, lwhy = _hyp_adj(used, "p_last", range(10))
    gs = {g: math.log(gc.get(g, 0) + 1) + HYP_K * ga[g] for g in range(1, 6)}
    ls = {d: math.log(l1.get(d, 0) + 1) + HYP_K * la[d] for d in range(10)}
    groups = sorted(gs, key=lambda g: (-gs[g], g))[:BUY_GROUPS]
    last = max(range(10), key=lambda d: (ls[d], -d))
    tens = sorted(range(10), key=lambda d: (-l10.get(d, 0), d))[:2]
    return {"groups": groups, "last1": last, "last2": [f"{t}{last}" for t in tens], "why": gwhy + [w for w in lwhy if w not in gwhy]}


def buy_hits(pk, win):
    return {"group": win["group"] in pk["groups"], "last1": int(win["number"][-1]) == pk["last1"],
            "last2": win["number"][-2:] in pk["last2"]}


def _score(rec, key, hits):
    for k, v in hits.items():
        n, m = rec.get(k, [0, 0])
        rec[k] = [n + 1, m + int(v)]


def load_ideas(db, target):
    """제미나이가 창조한 구매 아이디어 (AI 전략기획부 연금 몫 · 월요일) — 이번 연금 회차 것만"""
    try:
        rows = db.get("strategy_runs", {"select": "stats", "kind": "eq.ai_pension", "status": "eq.success",
                                        "order": "created_at.desc", "limit": "5"})
    except Exception:
        return [], None
    for r in rows:
        st = r.get("stats") or {}
        if st.get("buy_target") == target and st.get("buy_ideas"):
            return st["buy_ideas"], st.get("model")
    return [], None


def buy_block(nums, stores, track, latest, prev_payload, latest_winners, ideas=None, model=None):
    have = sorted(r for r in nums if r <= latest)
    st = (stores or {}).get("stores", [])[:BUY_STORES]
    out = {"stores": [{k: x.get(k) for k in ("store_code", "name", "region", "address", "first", "second", "last_round", "p_next")} for x in st],
           "stores_chance": round(sum(x.get("p_next") or 0 for x in st), 6),
           "chance": CHANCE, "online_note": "연금 1·2등의 약 44%는 인터넷 구매에서 나옵니다 (판매점 순위에서는 뺌)"}
    # 직전 회차 채점 → 실전 성적 (회차마다 한 번)
    pb = (prev_payload or {}).get("buy") or {}
    rec = {k: list(v) for k, v in (pb.get("record") or {}).items()}
    scored = None
    rec_rule = {k: list(v) for k, v in (pb.get("record_rule") or {}).items()}
    rec_ai = {k: list(v) for k, v in (pb.get("record_ai") or {}).items()}
    ideas_scored = []
    if pb and (prev_payload or {}).get("target_round") == latest and latest in nums and not pb.get("scored"):
        win = nums[latest]
        h = buy_hits(pb, win) if pb.get("groups") else {}
        h["stores"] = bool({x["store_code"] for x in pb.get("stores", [])} & set(latest_winners))
        _score(rec, "main", h)
        scored = h
        if (pb.get("rule_picks") or {}).get("groups"):
            _score(rec_rule, "rule", buy_hits(pb["rule_picks"], win))
        for i in pb.get("ideas") or []:
            ih = buy_hits(i, win)
            _score(rec_ai, "ai", ih)
            ideas_scored.append({"lens": i.get("lens"), "idea": i.get("idea"), "hits": ih})
    out.update(record=rec, record_rule=rec_rule, record_ai=rec_ai, scored_previous=scored, ideas_scored=ideas_scored)
    if len(have) < ENGINE_MIN:
        return dict(out, status="waiting", note=f"당첨번호 {len(have)}회 — {ENGINE_MIN}회부터 조 · 끝자리 추천")
    use = [nums[r] for r in have[-WINDOW:]]
    pk = buy_picks(use, (track or {}).get("used"))
    ideas = ideas or []
    if not ideas:   # 제미나이 추리를 통해서만 낸다 (2026-12-01) — 빈도 규칙은 채점 비교용으로만 남김
        return dict(out, stores=[], rule_picks=pk, status="waiting_ai", backtest=None,
                    note="제미나이 추리 대기 — 제미나이가 구매 아이디어를 내야 살 곳 · 살 것이 나옵니다 (금요일 연금 몫 · 실패하면 2시간마다 다시)")
    main = dict(pk, source="rule")
    if ideas:   # 제미나이가 창조한 첫 아이디어가 주력 (판매점은 아이디어가 고른 곳을 앞에)
        i0 = ideas[0]
        main = {"groups": i0["groups"], "last1": i0["last1"], "last2": i0["last2"], "why": [f"[{i0.get('lens')}] {i0.get('idea')}"],
                "source": "gemini"}
        pick = [x for x in out["stores"] if x["name"] in set(i0.get("stores") or [])]
        out["stores"] = (pick + [x for x in out["stores"] if x not in pick])[:BUY_STORES]
    # 되짚기 — 빈도 규칙만 (그 회차 직전까지의 기록)
    bt = Counter()
    rs = [r for r in have if r > have[0] + ENGINE_MIN][-BT_ROUNDS:]
    for r in rs:
        past = [nums[q] for q in have if q < r][-WINDOW:]
        for k, v in buy_hits(buy_picks(past), nums[r]).items():
            bt[k] += int(v)
    out.update(main, rule_picks=pk, ideas=ideas, model=model if ideas else None, status="ok", backtest={"rounds": len(rs), **{k: bt[k] for k in CHANCE}},
               rule="조 · 끝자리 = 최근 최대 200회 빈도(+1 평활) + 제미나이 연금 가설 방향 · 판매점 = 연금 명당 상위 5곳 — 가설 기반, 우연과 나란히 채점")
    return out


def public_summary(p):
    """일반 모드 공개 요약 — ① 추천번호(연금 번호 엔진) · ② 연금 판매점 (가설 트랙은 관리자 전용, 연구 원본 · 계수 없음)"""
    eng = p["engine"]
    stores = [{k: s.get(k) for k in ("store_code", "name", "region", "address", "first", "second", "last_round")}
              for s in (p.get("stores") or {}).get("stores", [])]
    return {
        "lottery": "pension", "target_round": p["target_round"], "draw_date": p["draw_date"], "final": p.get("final", False),
        "engine": {"status": eng["status"], "tickets": eng.get("tickets", []),
                   "note": None if eng["status"] == "ok" else "연금 번호 엔진을 준비하고 있습니다 (당첨번호 기록을 모으는 중).",
                   "rule": "최근 당첨번호 자리별 숫자 빈도 기반 추천" if eng["status"] == "ok" else None},
        "stores": stores,
        "disclaimer": "추천번호는 과거 당첨번호 기록에 기반한 참고용입니다. 연금복권 한 장의 1등 확률(1/5,000,000)은 어떤 번호든 같습니다.",
    }


def run(db, dry=False, now=None, final=False):
    """final: 추첨일(목) 아침 8시 최종 점검 — 그때까지 모인 자료로 다시 계산해 '최종본'으로 다시 낸다. 그 뒤로는 고정."""
    now = now or datetime.now(timezone.utc)
    nk = now.astimezone(KST)
    latest = latest_drawn(nk)
    target = latest + 1
    td = draw_date(target)
    if nk >= datetime(td.year, td.month, td.day, 18, tzinfo=KST):
        print(f"연금 {target}회 추첨일 18시 이후 — 고정 (다시 계산하지 않음)")
        return None
    if final and nk.date() != td:   # 예약 실행이 밀려 추첨일이 아닌 날 돌면 최종본으로 잠그지 않는다 (12/03 목 08시 실행이 금 06:58 에 돌아 345회를 잠금)
        print(f"연금 {target}회 추첨일({td})이 아님 — 최종본 대신 보통 갱신")
        final = False
    cur = db.get("research_results", {"select": "payload", "research_type": f"eq.{RESULT_TYPE}",
                                      "model_version": f"eq.{VERSION}", "target_round": f"eq.{target}", "limit": "1"})
    pl = (cur[0]["payload"] or {}) if cur else {}
    fa = pl.get("final_at")
    if pl.get("final") and fa and datetime.fromisoformat(fa).astimezone(KST).date() == td and not final:   # 추첨일에 낸 최종본만 고정
        print(f"연금 {target}회 최종본(추첨일 아침 8시) 이미 발행 — 고정")
        return None
    nums = load_numbers(db)
    winners = [r["dhlottery_code"] for r in db.get("winning_history", {"select": "dhlottery_code", "lottery_type": "eq.pension",
                                                                        "round": f"eq.{latest}"}) if r.get("dhlottery_code")]
    prev = db.get("research_results", {"select": "target_round,payload", "research_type": f"eq.{RESULT_TYPE}",
                                       "model_version": f"eq.{VERSION}", "target_round": f"eq.{latest}", "limit": "1"})
    prev_payload = prev[0]["payload"] if prev else None
    p = {"version": VERSION, "target_round": target, "latest_round": latest, "draw_date": td.isoformat(),
         "numbers_entered": len([r for r in nums if r <= latest]),
         "stores": stores_block(db, latest), "engine": engine_block(nums, latest, target),
         "track": track_block(db, nums, latest, target, prev_payload), "generated_at": now.isoformat(),
         "final": bool(final), "final_at": now.isoformat() if final else None}
    ideas, imodel = load_ideas(db, target)
    p["buy"] = buy_block(nums, p["stores"], p["track"], latest, prev_payload, winners, ideas, imodel)
    bu = p["buy"]
    print(f"구매 가이드 {bu['status']} · 조 {bu.get('groups')} · 끝 {bu.get('last1')} · 끝 2자리 {bu.get('last2')} · "
          f"되짚기 {bu.get('backtest')} · 실전 {bu.get('record')}")
    print(f"연금 {target}회 ({td}) · 당첨번호 입력 {p['numbers_entered']}회 · 엔진 {p['engine']['status']} · 가설 트랙 {p['track']['status']}")
    for s in p["stores"].get("stores", []):
        print(f"  명당 {s['name']} ({s['region']}) 1등 {s['first']} · 2등 {s['second']} · 최근 {s['last_round']}회 · 추정 {s['p_next'] * 100:.2f}%")
    for t in p["engine"].get("tickets", []):
        print(f"  엔진 {t['group']}조 {t['number']}")
    for t in p["track"].get("tickets", []):
        print(f"  가설 {t['group']}조 {t['number']}")
    row = {"research_type": RESULT_TYPE, "model_version": VERSION, "training_end_round": latest, "target_round": target, "payload": p}
    pub = {"lottery": "pension", "target_round": target, "payload": public_summary(p), "is_public_approved": True,
           "updated_at": now.isoformat()}
    json.dumps([row, pub], ensure_ascii=False)
    if dry:
        print("드라이런 — 저장 안 함")
        return p
    db.upsert("research_results", [row], "research_type,model_version,training_end_round,target_round")
    t_sc = bool(prev_payload and p["track"].get("scored_previous") and not prev_payload.get("track", {}).get("scored"))
    b_sc = bool(prev_payload and p["buy"].get("scored_previous") is not None and not (prev_payload.get("buy") or {}).get("scored"))
    if t_sc or b_sc:
        pp = dict(prev_payload)
        if t_sc:
            pp["track"] = dict(pp.get("track") or {}, scored=True)
        if b_sc:
            pp["buy"] = dict(pp.get("buy") or {}, scored=True)
        db.patch("research_results", {"research_type": f"eq.{RESULT_TYPE}", "model_version": f"eq.{VERSION}",
                                      "target_round": f"eq.{latest}"}, {"payload": pp})
    try:
        db.upsert("research_public_extra", [pub], "lottery,target_round")
    except RuntimeError as e:
        print(f"공개 요약 저장 생략 — research_v16_extra.sql 실행 필요 ({str(e)[:120]})")
    return p


def selfcheck():
    use = [{"group": 3, "number": "123457"}, {"group": 3, "number": "000017"}, {"group": 1, "number": "555557"}]
    pk = buy_picks(use)
    assert pk["groups"] == [3, 1] and pk["last1"] == 7 and pk["last2"] == ["57", "17"], pk
    hyp = [{"outcome": "p_last", "expect": "lower", "w_eff": 30.0, "median": 4.5, "statement": "[연금] x"}]
    assert buy_picks(use, hyp)["last1"] < 5                       # 가설 방향(낮다)이 빈도를 이김
    assert buy_hits(pk, {"group": 1, "number": "999957"}) == {"group": True, "last1": True, "last2": True}
    assert buy_hits(pk, {"group": 5, "number": "999950"}) == {"group": False, "last1": False, "last2": False}
    nums = {r: {"round": r, "group": 1 + r % 5, "number": f"{r:06d}"} for r in range(1, 61)}
    prev = {"target_round": 60, "buy": {"groups": [1, 2], "last1": 0, "last2": ["60"], "stores": [{"store_code": "A"}]}}
    b = buy_block(nums, {"stores": []}, {}, 60, prev, ["A"])
    assert b["status"] == "waiting_ai" and not b.get("groups") and b["rule_picks"]["groups"]   # 제미나이 없으면 번호 없음
    assert b["scored_previous"] == {"group": True, "last1": True, "last2": True, "stores": True}, b
    assert b["record"] == {"group": [1, 1], "last1": [1, 1], "last2": [1, 1], "stores": [1, 1]}
    idea = {"lens": "패턴적", "idea": "y", "groups": [5], "last1": 1, "last2": ["01"], "stores": []}
    b2 = buy_block(nums, {"stores": [{"store_code": "S", "name": "N"}]}, {}, 60, dict(prev, buy=dict(prev["buy"], ideas=[idea])), [], [idea], "g")
    assert b2["source"] == "gemini" and b2["groups"] == [5] and b2["rule_picks"]["groups"]
    assert b2["record_ai"]["group"] == [1, 0] and b2["ideas_scored"][0]["hits"]["last1"] is False
    assert buy_block(nums, {"stores": []}, {}, 60, dict(prev, buy=dict(prev["buy"], scored=True)), [])["record"] == {}
    print("selfcheck ok")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--dry-run", action="store_true")
    ap.add_argument("--selfcheck", action="store_true")
    ap.add_argument("--final", action="store_true", help="추첨일(목) 아침 8시 최종 점검 · 최종본 발행")
    a = ap.parse_args()
    if a.selfcheck:
        return selfcheck()
    url, key = os.environ.get("SUPABASE_URL"), os.environ.get("SUPABASE_KEY")
    if not url or not key:
        sys.exit("SUPABASE_URL / SUPABASE_KEY 환경변수가 필요합니다")
    if not a.dry_run and os.environ.get("GITHUB_ACTIONS") != "true":
        sys.exit("저장은 서버(GitHub Actions)에서만 합니다. 로컬은 --dry-run 만 허용")
    run(R.Db(url, key, dry=a.dry_run), a.dry_run, final=a.final)


if __name__ == "__main__":
    main()
