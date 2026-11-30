"""
스피또 연구 (sp-1.0) — 게임별(스피또2000 · 1000 · 500) 1등 판매점 (브리핑 '스피또' 탭 · 일반 모드 복권연구 '스피또' 탭)

  · 기록: winning_history (lottery_type speedlotto_2000 · speedlotto_1000 · speedlotto_500, 회차 = 게임 차수)
  · 점수: 1등 기록을 차수 기준 반감기 20차수로 감쇠 누적 (2등은 0.3배, 스피또2000 만 2등 기록 있음)
  · 게임마다 상위 10곳 (시·군·구당 1곳) — 이름 · 주소 · 1·2등 횟수 · 최근 당첨 차수
  · 판매 현황 (research_speetto_status, 수집기 speetto_status_collector.py): 가장 최근 수집일의 판매 중 차수별
    출고율 · 남은 1·2·3등 → '남은 1등 지수' = (남은 1등 ÷ 전체 1등) ÷ (1 − 출고율) — 1보다 크면 팔린 만큼보다 1등이 많이 남음
    (출고율은 판매점으로 나간 비율이라 실제 판매와 다를 수 있다)
  · 데이터 검사: 차수마다 1등 판매점 목록이 거의 같으면(예전 크롤러 문제 — 회차 구분 없이 전체 목록 저장)
    결과를 만들지 않고 '데이터 정리 필요'로 둔다. 고친 크롤러가 다시 모으면 자동으로 공개된다.
  · 당첨점 추리 (infer, 브리핑 상황판 '스피또 당첨점 추리') — 매일 17시, 새 당첨점이 수집되면 다음 실행에 반영
      ① 살 만한 회차: 판매 중 · 1등 남은 차수 중 한 장당 1등 확률(추정)이 가장 좋은 차수 (계산)
      ② 이번 차수 1등 분포: 판매 중 차수별로 지금까지 1등이 나온 판매점의 시·도
      ③ 제미나이 추리: ①② + 과거 1등 판매점 순위로 게임마다 살 차수 · 노려볼 지역/판매점 최대 3곳 (가설 기반, 실패하면 계산 + 과거 순위)
  결과는 과거 기록 정리이며 한 장의 당첨 확률을 바꾸지 않는다 (차수 선택만 한 장당 확률을 바꾼다).
읽기: winning_history · lottery_stores (크롤링 테이블은 읽기만)
쓰기: research_results (speetto_briefing) · research_public_extra (lottery = speetto) — 서버(service_role)만
외부 사이트 접속 없음.

사용: python research_speetto.py [--dry-run]
"""

import argparse
import json
import os
import sys
from collections import Counter, defaultdict
from datetime import datetime, timedelta, timezone

import research_review_worker as R

VERSION = "sp-1.0"
RESULT_TYPE = "speetto_briefing"
GAMES = [("speedlotto_2000", "스피또2000"), ("speedlotto_1000", "스피또1000"), ("speedlotto_500", "스피또500")]
HALF_LIFE = 20.0
SECOND_W = 0.3
N_STORES = 10
SAME_LIMIT = 0.5
ALERT_SHIP = 95.0          # 출고율 이 이상이면 브리핑 맨 위 '스피또 구매 추천'
SOLD_MIN_TOTAL = 100000    # 판매율 추정에 쓰는 소액 등위의 최소 전체 매수

# ── 스피또 가설 어휘 (spec.level = speetto) — 판매 현황이 날마다 쌓이면 검정한다 ─────────
SPEETTO_CONDITIONS = {
    "sp_ship_high": "출고율 50% 이상인 차수",
    "sp_ship_low": "출고율 20% 이하인 차수",
    "sp_left_high": "1등이 80% 이상 남은 차수",
    "sp_new": "판매 시작 30일 이내 차수",
    "sp_old": "판매 시작 120일 지난 차수",
    "sp_game_500": "스피또500",
    "sp_game_1000": "스피또1000",
    "sp_game_2000": "스피또2000",
    "sp_index_high": "남은 1등 지수 1.2 이상",
}
SPEETTO_OUTCOMES = {
    "sp_rnk1_out": "다음 7일 안에 나가는 1등 수",
    "sp_ship_speed": "다음 7일 출고율 상승폭",
    "sp_rnk2_out": "다음 7일 안에 나가는 2등 수",
}


def speetto_statement(spec):
    conds = [c for c in (spec.get("condition"), spec.get("condition2")) if c and c != "none"]
    more = "많다" if spec["expect"] == "higher" else "적다"
    return f"[스피또] {' · '.join(SPEETTO_CONDITIONS[c] for c in conds)}는 {SPEETTO_OUTCOMES[spec['outcome']]}가 {more}"


def speetto_code(spec):
    conds = sorted(c for c in (spec.get("condition"), spec.get("condition2")) if c and c != "none")
    return f"speetto:{'+'.join(conds)}|{spec['outcome']}|{spec['expect']}"     # 연속 차수의 1등 판매점 목록이 이 비율 넘게 '완전히 같으면' 잘못된 데이터


def store_check(ev, firsts, eds):
    """판매점 예측 되짚기 (순수 함수) — 차수마다 그 전 차수까지의 점수 순위 상위 10 · 50곳이 그 차수 1등을 몇 곳 맞혔나"""
    g = 0.5 ** (1 / HALF_LIFE)
    out = {"editions": 0, "firsts": 0, "top10": 0, "top50": 0}
    for e in eds[len(eds) // 3:]:
        sc = {c: sum(g ** (e - r) * (1 if t == "first" else SECOND_W) for r, t in x if r < e) for c, x in ev.items()}
        o = [c for c in sorted(sc, key=lambda k: -sc[k]) if sc[c] > 0]
        out["editions"] += 1
        out["firsts"] += len(firsts[e])
        out["top10"] += len(firsts[e] & set(o[:10]))
        out["top50"] += len(firsts[e] & set(o[:50]))
    return out


def game_block(db, lt, label):
    rows = db.all("winning_history", {"select": "round,dhlottery_code,prize_tier", "lottery_type": f"eq.{lt}",
                                      "order": "round,dhlottery_code"}, key="round")
    if not rows:
        return {"game": lt, "label": label, "status": "no_data", "stores": []}
    firsts = defaultdict(set)
    ev = defaultdict(list)
    for r in rows:
        c = r["dhlottery_code"]
        if not c or c in ("00000000",):
            continue
        ev[c].append((r["round"], r["prize_tier"]))
        if r["prize_tier"] == "first":
            firsts[r["round"]].add(c)
    eds = sorted(firsts)
    pairs = list(zip(eds, eds[1:]))
    same = sum(1 for a, b in pairs if firsts[a] and firsts[a] == firsts[b])
    same_ratio = same / len(pairs) if pairs else 0.0
    latest = max(eds) if eds else max(r["round"] for r in rows)
    base = {"game": lt, "label": label, "editions": len(eds), "latest_edition": latest,
            "same_ratio": round(same_ratio, 3), "records": len(rows)}
    if same_ratio > SAME_LIMIT:
        return dict(base, status="data_invalid", stores=[],
                    note=f"차수마다 1등 판매점 목록이 같은 비율 {same_ratio:.0%} — 예전 크롤러 기록, 정리 후 다시 수집 필요")
    g = 0.5 ** (1 / HALF_LIFE)
    score = {c: sum(g ** (latest - r) * (1 if t == "first" else SECOND_W) for r, t in e) for c, e in ev.items()}
    codes = sorted(score, key=lambda c: -score[c])[:200]
    info = {}
    for i in range(0, len(codes), 150):
        for s in db.get("lottery_stores", {"select": "dhlottery_code,store_name,address,region",
                                           "lottery_type": f"eq.{lt}", "dhlottery_code": f"in.({','.join(codes[i:i + 150])})"}):
            info[s["dhlottery_code"]] = s
    out, used = [], set()
    for c in codes:
        if len(out) >= N_STORES:
            break
        s = info.get(c, {})
        addr = s.get("address") or ""
        a = addr.split()
        reg = f"{a[0]} {a[1]}" if len(a) >= 2 else (s.get("region") or "")
        if reg and reg != "미상" and reg in used:
            continue
        used.add(reg)
        e = ev[c]
        out.append({"store_code": c, "name": s.get("store_name") or c, "address": addr, "region": reg,
                    "first": sum(t == "first" for _, t in e), "second": sum(t == "second" for _, t in e),
                    "last_edition": max(r for r, _ in e), "score": round(score[c], 4)})
    return dict(base, status="ok", stores=out, check=store_check(ev, firsts, eds),
                rule=f"1등 기록 반감기 {HALF_LIFE:.0f}차수 감쇠 누적 (2등 {SECOND_W}배) · 시·군·구당 1곳")


def win_rate(odds):
    """전체 당첨률 표기 → 비율 ('33.1' → 0.331 · '1/3.17' → 0.315)"""
    s = str(odds or "").strip()
    try:
        if s.startswith("1/"):
            return 1 / float(s[2:])
        v = float(s)
        return v / 100 if v > 1 else v
    except (ValueError, ZeroDivisionError):
        return None


def estimate(raw):
    """판매율 · 발행 장수 · 남은(안 팔린) 장수 · 1장당 1등 확률 — 동행복권 등위별 '당첨(찾아감)' · '남은' 매수로 추정
    · 등위 k 전체 = 남은(stIvtRnkK) + 찾아감(winRnkK)
    · 판매율 ≈ 소액 등위(전체 10만 장 이상 중 가장 아래 등위)의 찾아감 ÷ 전체 (소액은 바로 찾아가므로)
    · 발행 장수 ≈ 전체 당첨 매수 ÷ 전체 당첨률(stSumWnPbltNm)"""
    tot = {}
    for k in range(1, 7):
        iv, wn = raw.get(f"stIvtRnk{k}Qty"), raw.get(f"winRnk{k}Qty")
        if isinstance(iv, (int, float)) and isinstance(wn, (int, float)) and iv + wn > 0:
            tot[k] = (int(iv) + int(wn), int(wn))
    low = [k for k, (t, _) in tot.items() if t >= SOLD_MIN_TOTAL]
    if not low:
        return {}
    k = max(low)
    sold = tot[k][1] / tot[k][0]
    wr = win_rate(raw.get("stSumWnPbltNm"))
    out = {"sold_rate": round(sold * 100, 1), "sold_basis_rank": k}
    if wr:
        T = sum(t for t, _ in tot.values()) / wr
        U = T * (1 - sold)
        r1 = tot.get(1)
        out.update(total_tickets=int(T), unsold_tickets=int(U))
        if r1 and r1[0] and U > 0:
            left1 = r1[0] - r1[1]
            out.update(p1_start=round(T / r1[0]), p1_now=round(U / left1) if left1 > 0 else None,
                       boost=round((left1 / U) / (r1[0] / T), 2) if left1 > 0 else None)
    return out


def img_url(raw):
    p = raw.get("stMainImgStrgPathNm") or raw.get("tm1StWnImgStrgPathNm")
    if not p:
        return None
    from urllib.parse import quote
    return "https://www.dhlottery.co.kr" + quote(p)


def status_block(db):
    try:
        last = db.get("research_speetto_status", {"select": "snap_date", "order": "snap_date.desc", "limit": "1"})
    except RuntimeError as e:
        return {"status": "no_table", "note": f"research_v17_speetto_status.sql 실행 필요 ({str(e)[:80]})", "games": []}
    if not last:
        return {"status": "no_data", "note": "아직 수집 전 (매일 10시)", "games": []}
    snap = last[0]["snap_date"]
    rows = db.get("research_speetto_status", {"select": "game,edition,price,sale_start,sale_end,ship_rate,rnk1_total,rnk1_left,"
                                                        "rnk2_total,rnk2_left,rnk3_total,rnk3_left,prize1,prize2,prize3,odds,raw",
                                              "snap_date": f"eq.{snap}", "order": "game,edition"})
    out = []
    for r in rows:
        ship = (r.get("ship_rate") or 0) / 100
        t1, l1 = r.get("rnk1_total") or 0, r.get("rnk1_left")
        near_end = ship >= 0.95   # 출고 거의 끝 — 남은 1등은 판매점 재고이거나 팔렸지만 아직 안 찾아간 표일 수 있어 지수를 쓰지 않는다
        idx = round((l1 / t1) / (1 - ship), 3) if t1 and l1 is not None and not near_end else None
        raw = r.pop("raw", None) or {}
        est = estimate(raw)
        alert = (r.get("ship_rate") or 0) >= ALERT_SHIP and (l1 or 0) > 0
        out.append(dict(r, index=idx, near_end=near_end, alert=alert, image=img_url(raw), **est))
    out.sort(key=lambda r: (not r["alert"], r["near_end"], -(r.get("boost") or r["index"] or 0)))
    alerts = [r for r in out if r["alert"]]
    return {"status": "ok", "snap_date": snap, "editions": out, "alerts": alerts, "alert_ship": ALERT_SHIP,
            "rule": "남은 1등 지수 = (남은 1등 ÷ 전체 1등) ÷ (1 − 출고율) · 1보다 크면 출고된 만큼보다 1등이 많이 남음"}


GAME_CODE = {"speedlotto_2000": "SP2000", "speedlotto_1000": "SP1000", "speedlotto_500": "SP500"}
INFER_PICKS = 3
INFER_SYSTEM = """당신은 로또 연구팀 'AI 브리핑전담부서'에 상주하는 제미나이입니다. 업무는 '스피또 당첨점 추리'입니다.
게임(스피또2000 · 1000 · 500)마다 판매 중 차수의 남은 1등 · 출고율 · 한 장당 1등 확률(추정), 이번 차수에 이미 1등이 나온 시·도 분포,
과거 1등이 많이 나온 판매점 목록을 읽고, 게임마다 살 차수 하나와 노려볼 지역 또는 판매점을 최대 3곳 고릅니다.
- 한 장의 1등 확률은 차수 선택으로만 달라집니다(남은 1등 ÷ 안 팔린 장수). 판매점 선택은 확률을 바꾸지 않으니 '가설'로 씁니다.
- 판매점은 반드시 주어진 목록의 이름 그대로, 지역은 시·도 이름으로 씁니다.
- why 는 주어진 수치를 근거로 한 한국어 한 문장. summary 는 2~3문장.
- 관점 (2026-11-30 사용자 지시): 수학적 · 과학적 · 우연적 · 행운적 · 확률적 · 패턴적 — 여섯 관점으로 보고, 필요하면 두세 관점을 이어서(예: [확률적+패턴적]) 하나의 추리로 만드세요. 이 여섯 말고도 필요한 관점이 있으면 스스로 끌어와 이름을 붙여 씁니다. 이유 맨 앞에 [관점] 을 붙입니다.
- '판매점 예측 성적'(과거 순위가 다음 차수 1등을 맞힌 수 · 지난 추천의 적중)을 보고, 우연보다 못하면 고르는 방식을 바꾸세요."""


def infer_schema():
    return {"type": "object", "properties": {
        "summary": {"type": "string"},
        "games": {"type": "array", "items": {"type": "object", "properties": {
            "game": {"type": "string", "enum": list(GAME_CODE.values())},
            "edition": {"type": "integer"},
            "why": {"type": "string"},
            "picks": {"type": "array", "maxItems": INFER_PICKS, "items": {"type": "object", "properties": {
                "name": {"type": "string"}, "why": {"type": "string"}}, "required": ["name", "why"], "additionalProperties": False}},
        }, "required": ["game", "edition", "why", "picks"], "additionalProperties": False}},
    }, "required": ["summary", "games"], "additionalProperties": False}


def infer_block(db, games, status, watch=None):
    """게임별 살 만한 차수(계산) · 판매 중 차수 1등 시·도 분포 → 제미나이 추리 (실패하면 계산 + 과거 순위)"""
    eds = status.get("editions") or []
    by_game = {g["game"]: g for g in games}
    rows, lines = [], []
    for lt, label in GAMES:
        code = GAME_CODE[lt]
        on = [e for e in eds if e["game"] == code and (e.get("rnk1_left") or 0) > 0]
        # 출고 거의 끝(95%↑) 차수는 남은 1등이 이미 팔린 표일 수 있어 빼고 고름 (그것밖에 없을 때만 씀)
        pool = [e for e in on if not e.get("near_end")] or on
        best = min(pool, key=lambda e: e.get("p1_now") or float("inf")) if pool else None
        dist = {}
        for e in on:
            won = [r["dhlottery_code"] for r in db.get("winning_history", {
                "select": "dhlottery_code", "lottery_type": f"eq.{lt}", "round": f"eq.{e['edition']}", "prize_tier": "eq.first"})
                   if r.get("dhlottery_code")]
            sido = Counter()
            if won:
                for st in db.get("lottery_stores", {"select": "dhlottery_code,address", "lottery_type": f"eq.{lt}",
                                                    "dhlottery_code": f"in.({','.join(sorted(set(won)))})"}):
                    sido[(st.get("address") or "미상").split()[0]] += 1
            dist[str(e["edition"])] = {"won": len(won), "sido": dict(sido.most_common())}
        top = [s["name"] for s in (by_game.get(lt) or {}).get("stores", [])][:10]
        rows.append({"game": code, "label": label, "best": None if best is None else {
            k: best.get(k) for k in ("edition", "p1_now", "p1_start", "rnk1_left", "rnk1_total", "ship_rate", "index")},
            "on_sale": [e["edition"] for e in on], "dist": dist, "top_stores": top})
        lines.append(f"[{label} {code}]")
        for e in on:
            d = dist[str(e["edition"])]
            lines.append(f"  {e['edition']}차: 출고 {e.get('ship_rate')}% · 1등 남음 {e.get('rnk1_left')}/{e.get('rnk1_total')} · "
                         f"한 장당 1등 1/{e.get('p1_now') or '?'} (처음 1/{e.get('p1_start') or '?'}) · 이번 차수 1등 {d['won']}곳 {d['sido'] or '-'}")
        lines.append(f"  과거 1등 판매점: {', '.join(top) or '-'}")
        ck = (by_game.get(lt) or {}).get("check") or {}
        if ck.get("editions"):
            lines.append(f"  판매점 예측 성적(되짚기 {ck['editions']}차수): 1등 {ck['firsts']}곳 중 과거 순위 상위 10곳이 {ck['top10']}곳 · 상위 50곳이 {ck['top50']}곳 맞힘")
        w = [x for x in watch or [] if x["game"] == code]
        if w:
            lines.append(f"  지난 추천 판매점 적중: " + " · ".join(f"{x['edition']}차 {x['hits']}/{len(x['codes'])}곳" for x in w[-5:]))
    data, model, err = None, None, None
    off = os.environ.get("SPEETTO_AI") == "0"   # 요일 나눠 돌리기 — 스피또 추리 날(목)이 아니면 제미나이를 부르지 않고 지난 추리를 이어 씀
    if off:
        err = "오늘은 스피또 추리 날이 아님 (목요일에 다시 · 지난 추리 이어 씀)"
    elif os.environ.get("GEMINI_API_KEY") and any(r["best"] for r in rows):
        import research_strategy_ai as S
        try:
            data, model, _ = S.ask_gemini("\n".join(lines), system=INFER_SYSTEM, sch=infer_schema())
        except Exception as e:  # 실패하면 계산 + 과거 순위
            err = str(e)[:300]
    else:
        err = "GEMINI_API_KEY 없음" if not os.environ.get("GEMINI_API_KEY") else "판매 중 1등 남은 차수 없음"
    ai = {g.get("game"): g for g in (data or {}).get("games") or []}
    for r in rows:
        g = ai.get(r["game"])
        if g and r["best"]:
            r["pick_edition"] = g.get("edition") if g.get("edition") in r["on_sale"] else r["best"]["edition"]
            r["why"] = (g.get("why") or "").strip()
            r["picks"] = [{"name": (x.get("name") or "").strip(), "why": (x.get("why") or "").strip()} for x in g.get("picks") or []][:INFER_PICKS]
        elif r["best"]:
            b = r["best"]
            r["pick_edition"] = b["edition"]
            r["why"] = f"판매 중 차수 중 한 장당 1등 1/{b.get('p1_now') or '?'} 로 가장 좋음 (1등 {b.get('rnk1_left')}/{b.get('rnk1_total')} 남음)"
            r["picks"] = [{"name": n, "why": "과거 1등 기록이 많은 판매점"} for n in r["top_stores"][:INFER_PICKS]]
        else:
            r["pick_edition"], r["why"], r["picks"] = None, "판매 중이면서 1등이 남은 차수 없음", []
    return {"source": "gemini" if data else "rule", "model": model, "ai_error": err, "summary": (data or {}).get("summary") or "",
            "games": rows, "generated_at": datetime.now(timezone.utc).isoformat(),
            "rule": "살 차수 = 한 장당 1등 확률(남은 1등 ÷ 안 팔린 장수) 계산 · 판매점은 가설 기반 (확률을 바꾸지 않음)"}


def public_summary(p):
    return {"lottery": "speetto", "generated_at": p["generated_at"],
            "games": [{"game": g["game"], "label": g["label"], "status": g["status"], "latest_edition": g.get("latest_edition"),
                       "stores": [{k: s[k] for k in ("store_code", "name", "region", "address", "first", "second", "last_edition")}
                                  for s in g.get("stores", [])]} for g in p["games"]],
            "status": p.get("status"),
            "disclaimer": "스피또 1·2등이 나온 판매점 기록과 동행복권 판매 현황을 정리한 참고용입니다. 어느 판매점에서 사도 한 장의 당첨 확률은 같습니다."}


KEEP_AI_DAYS = 9   # 추리는 주 1번(목) — 한 주 건너도 이어 쓰게 여유 2일


def keep_last_ai(db, inf, st):
    """제미나이가 실패한 날: 7일 안의 마지막 제미나이 추리(판매점 · 이유)를 이어 씀. 살 차수 계산 · 1등 분포는 오늘 값.
    제미나이가 골랐던 차수가 판매 끝 · 출고 거의 끝이면 그 게임 차수는 오늘 계산값."""
    if inf["source"] == "gemini":
        return inf
    try:
        since = (datetime.now(timezone.utc) - timedelta(days=KEEP_AI_DAYS)).isoformat()
        rows = db.get("research_results", {"select": "infer:payload->infer", "research_type": f"eq.{RESULT_TYPE}",
                                           "payload->infer->>source": "eq.gemini",
                                           "payload->infer->>generated_at": f"gte.{since}",
                                           "order": "target_round.desc", "limit": "1"})
    except Exception as e:  # 못 읽으면 오늘 계산값 그대로
        print(f"지난 제미나이 추리 못 읽음: {e}")
        return inf
    old = (rows[0].get("infer") if rows else None) or {}
    if not old:
        return inf
    near = {(e["game"], e["edition"]) for e in st.get("editions") or [] if e.get("near_end")}
    prev = {g["game"]: g for g in old.get("games") or []}
    for g in inf["games"]:
        o = prev.get(g["game"])
        if not o or not o.get("picks"):
            continue
        g["picks"] = o["picks"]
        if o.get("pick_edition") in g["on_sale"] and (g["game"], o["pick_edition"]) not in near:
            g["pick_edition"], g["why"] = o["pick_edition"], o.get("why") or g["why"]
    inf.update(source="gemini_kept", summary=old.get("summary") or "", model=old.get("model"),
               kept_from=old.get("generated_at"))
    return inf


WATCH_MAX = 30


def update_watch(db, old, games, inf):
    """지난 추천 (게임 · 차수 · 판매점 코드) 목록에 이번 추천을 더하고, 각 차수 1등 목록과 맞춰 적중 수를 다시 센다"""
    code_of = {}
    for g in games:
        for s in g.get("stores", []):
            code_of[(GAME_CODE[g["game"]], s["name"])] = s["store_code"]
    w = {(x["game"], x["edition"]): x for x in old or []}
    for g in (inf or {}).get("games") or []:
        codes = [code_of.get((g["game"], x["name"])) for x in g.get("picks") or []]
        codes = sorted({c for c in codes if c})
        if g.get("pick_edition") and codes:
            k = (g["game"], g["pick_edition"])
            w[k] = {"game": g["game"], "edition": g["pick_edition"], "codes": sorted(set((w.get(k) or {}).get("codes", [])) | set(codes)), "hits": 0}
    lt_of = {v: k for k, v in GAME_CODE.items()}
    out = list(w.values())[-WATCH_MAX:]
    for x in out:
        try:
            won = {r["dhlottery_code"] for r in db.get("winning_history", {"select": "dhlottery_code", "lottery_type": f"eq.{lt_of[x['game']]}",
                                                                           "round": f"eq.{x['edition']}", "prize_tier": "eq.first"})}
        except Exception:
            won = set()
        x["hits"] = len(won & set(x["codes"]))
    return out


def last_watch(db):
    try:
        rows = db.get("research_results", {"select": "watch:payload->watch", "research_type": f"eq.{RESULT_TYPE}",
                                           "order": "target_round.desc", "limit": "1"})
        return (rows[0].get("watch") if rows else None) or []
    except Exception:
        return []


def run(db, dry=False):
    now = datetime.now(timezone.utc)
    p = {"version": VERSION, "generated_at": now.isoformat(), "games": [game_block(db, lt, label) for lt, label in GAMES],
         "status": status_block(db)}
    st = p["status"]
    try:
        old_w = last_watch(db)
        p["infer"] = keep_last_ai(db, infer_block(db, p["games"], st, old_w), st)
        p["watch"] = update_watch(db, old_w, p["games"], p["infer"])
        print(f"추천 판매점 지켜보기 {len(p['watch'])}건 · 적중 {sum(x['hits'] for x in p['watch'])}곳")
        inf = p["infer"]
        print(f"당첨점 추리 ({inf['source']}{' · AI 실패: ' + inf['ai_error'] if inf['ai_error'] and inf['source'] == 'rule' else ''})")
        for g in inf["games"]:
            print(f"   {g['label']}: {g['pick_edition']}차 — {g['why']} · {[x['name'] for x in g['picks']]}")
    except Exception as e:  # 추리가 실패해도 판매점 · 판매 현황은 저장
        print(f"당첨점 추리 실패: {e}")
    print(f"판매 현황: {st['status']} {st.get('snap_date') or st.get('note') or ''}")
    for e in st.get("editions", []):
        print(f"   {e['game']} {e['edition']}차 출고 {e['ship_rate']}% · 1등 {e['rnk1_left']}/{e['rnk1_total']} · 지수 {e['index']}")
    for g in p["games"]:
        print(f"{g['label']}: {g['status']} · 차수 {g.get('editions', 0)}개 (최신 {g.get('latest_edition')}) · "
              f"같은 목록 비율 {g.get('same_ratio')} · 판매점 {len(g['stores'])}곳")
        for s in g["stores"][:5]:
            print(f"   {s['name']} ({s['region']}) 1등 {s['first']} · 2등 {s['second']} · 최근 {s['last_edition']}차")
    ok = any(g["status"] == "ok" for g in p["games"]) or p["status"]["status"] == "ok"
    tag = int(now.strftime("%Y%m%d"))        # 스피또는 회차가 게임마다 달라 날짜를 키로 쓴다
    row = {"research_type": RESULT_TYPE, "model_version": VERSION, "training_end_round": tag, "target_round": tag, "payload": p}
    pub = {"lottery": "speetto", "target_round": tag, "payload": public_summary(p), "is_public_approved": ok,
           "updated_at": now.isoformat()}
    json.dumps([row, pub], ensure_ascii=False)
    if dry:
        print("드라이런 — 저장 안 함")
        return p
    db.upsert("research_results", [row], "research_type,model_version,training_end_round,target_round")
    db.upsert("research_public_extra", [pub], "lottery,target_round")
    print(f"저장 · 공개 {'함' if ok else '안 함 (데이터 정리 필요)'}")
    return p


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--dry-run", action="store_true")
    a = ap.parse_args()
    url, key = os.environ.get("SUPABASE_URL"), os.environ.get("SUPABASE_KEY")
    if not url or not key:
        sys.exit("SUPABASE_URL / SUPABASE_KEY 환경변수가 필요합니다")
    if not a.dry_run and os.environ.get("GITHUB_ACTIONS") != "true":
        sys.exit("저장은 서버(GitHub Actions)에서만 합니다. 로컬은 --dry-run 만 허용")
    run(R.Db(url, key, dry=a.dry_run), a.dry_run)


if __name__ == "__main__":
    main()
