# -*- coding: utf-8 -*-
"""반대로세트 (rv-1.6) — 2026-12-16 사용자 구상 · 서버(GitHub Actions) 전용 저장

rv-1.6 (2026-12-20 사용자 승인 · 1256회부터): 재료 규칙 두 개(① 가설 트랙 빼기 · ② 안겹침 먼저)를 최근 16회차 성적으로 켜고 끈다.
  매 회차 등록 때 규칙이 뺀 번호 · 남긴 번호 · 먼저 쓴 번호 · 나머지를 research_results(reverse_rules)에 적고(규칙이 꺼져 있어도 적음),
  추첨된 기록이 16회차 모이면 ① 뺀 공유 번호가 남긴 공유 번호보다 더 많이 나왔으면 끔 ② 먼저 쓴 번호가 나머지보다 덜 나왔으면 끔.
  다시 규칙 쪽이 나아지면 켠다. 16회차가 모이기 전에는 둘 다 켬(1001~1254회 대조 결과대로).

rv-1.5 (같은 날 사용자 결정 · 1255회 다시 뽑기부터): 나눠 담기 — '선택 안 된 번호'를 세트마다 돌아가며 한 번씩만 나눠 담고
  (안겹침이 고른 번호 먼저), 남는 자리는 가장 덜 쓰인 번호로 채운다. 반대로세트끼리는 공유 번호 말고 같은 번호를 다시 쓰지 않는다.
  rv-1.4 는 선택 안 된 번호가 7개뿐인 주(뮤즈 5세트)에 3세트가 거의 같아졌다(5 · 8 · 11 · 25 · 43 이 모두에).

rv-1.4 (같은 날 사용자 결정 · 1256회부터): 안겹침(no_overlap) 5세트도 재료로 — '선택 안 된 번호' 자리 중 한 자리는
  안겹침이 고른 번호에서 뽑는다(그런 번호가 없으면 rv-1.3 과 같다). 대조: 안 고른 번호 중 재료가 고른 쪽 13~14.8% · 아닌 쪽 12~12.9% (우연 범위 안).

rv-1.3 (같은 날 사용자 승인 · 1256회부터): 예전 가설 트랙(ht-1.0) 5세트를 재료로 — 공유 번호 중 가설 트랙이 고른 번호는 뺀다
  (다 빠지면 그대로). 1001~1254회 대조: 가설 트랙도 고른 공유 번호 11.8% · 안 고른 공유 번호 14.8% 출현(우연 13.3%).
  210가지 대조 중 하나라 우연일 수 있음 — 매주 채점으로 지켜본다. 가설 트랙 등록이 없으면 rv-1.2 와 같다.

rv-1.2 (같은 날 사용자 결정): 공유 번호 = 세 묶음(비인기 · 삼안엔진 · 제미나이) '모두'에 나온 번호.
  그런 번호가 하나도 없는 주에만 두 묶음 이상에 나온 번호로 물러난다. rv-1.1(두 묶음 이상)은 등록된 적 없음.

rv-1.1 (같은 날 사용자 지적): 공유 번호 = 세 묶음(비인기 · 삼안엔진 · 제미나이) 중 '두 묶음 이상'에 나온 번호.
  rv-1.0(1255회)은 아무 2세트에만 겹쳐도 공유로 쳐서 같은 묶음 안에서만 겹친 번호(32 = 지피티 · 뮤즈)가 들어갔다. 아래 설명의 '2세트 이상'은 '두 묶음 이상'으로 읽을 것.

본 브리핑에서 사는 세트(비인기 · 삼안엔진 · 제미나이 — 서버가 정한 몫만큼)의 번호를 보고 5세트를 만든다.
  · 공유 번호 = 그 세트들 중 2세트 이상에 나온 번호 → 세트마다 1~2개
  · 선택 안 된 번호 = 그 세트들 어디에도 안 나온 번호 → 세트의 나머지 자리
    (선택 안 된 번호가 모자라면 가장 덜 쓰인 번호로 채우고 그 사실을 저장)
회차 번호로 난수를 고정한다 — 같은 회차는 항상 같은 결과.
등록: 비인기(수 0시 KST)가 등록된 뒤 · 판매 마감 전에 research_predictions(reverse_set · rv-1.0)에 한 번, 그 뒤 고정.
      제미나이 번호가 수요일에도 없으면 목요일부터는 비인기 · 삼안엔진만 보고 만든다.
번호를 맞히는 힘은 우연과 같다 — 다른 세트가 비워 둔 번호를 덮는 것이 전부다. '확률이 높다'고 쓰지 않는다.
채점 짝: 앱 briefing_hit_check.kHitGroups ↔ research_debrief_worker.GROUPS.

사용: python research_reverse.py --publish [--dry-run]   ·   python research_reverse.py --selfcheck
"""

import argparse
import os
import random
import sys
from collections import Counter
from datetime import datetime, timedelta, timezone

ALGO, VERSION = "reverse_set", "rv-1.6"
RULES_TYPE, RULE_ROUNDS = "reverse_rules", 16
COUNCIL = ["council_muse", "council_gpt", "council_claude"]
REDO_ROUNDS = {1255}   # 2026-12-16 사용자 지시 — 이 회차만 새 기준으로 한 번 더 뽑음 (rv-1.0 등록본은 그대로 두고 새 버전으로 나란히 · research_council.REDO_ROUNDS 와 짝)


def reverse_sets(groups, seed, n=5, avoid=(), prefer=()):
    """groups = 묶음별 사는 세트 목록 [[세트…], …] → (5세트, 공유 번호, 선택 안 된 번호, 모자라서 빌려 쓴 번호) — 순수 함수"""
    use = Counter(x for g in groups for s in g for x in s)
    in_groups = Counter(x for g in groups for x in {x for s in g for x in s})
    shared = sorted(x for x in in_groups if in_groups[x] == len(groups) > 1) \
        or sorted(x for x in in_groups if in_groups[x] >= 2)     # 모든 묶음에 나온 번호 — 없으면 두 묶음 이상
    shared = [x for x in shared if x not in avoid] or shared     # rv-1.3: 재료(가설 트랙)가 고른 공유 번호는 뺌 — 다 빠지면 그대로
    unused = [x for x in range(1, 46) if x not in use]
    rng = random.Random(seed)
    deal = unused[:]
    rng.shuffle(deal)
    deal.sort(key=lambda x: x not in prefer)         # 재료(안겹침)가 고른 번호 먼저 나눠 담음
    fill = sorted(use)
    rng.shuffle(fill)
    fill.sort(key=lambda x: use[x])                  # 모자란 자리 — 가장 덜 쓰인 번호부터
    out = [rng.sample(shared, min(len(shared), 1 + i % 2)) for i in range(n)]   # 공유 번호 1개 · 2개를 번갈아
    i = 0
    for x in deal:                                   # 선택 안 된 번호를 세트마다 돌아가며 한 번씩만
        if all(len(s) == 6 for s in out):
            break
        while len(out[i % n]) == 6:
            i += 1
        out[i % n].append(x)
        i += 1
    borrowed = []
    for s in out:
        while len(s) < 6:
            x = next((x for x in fill if x not in s and x not in borrowed), None) or next(x for x in fill if x not in s)
            s.append(x)
            borrowed.append(x)
    return [sorted(s) for s in out], shared, unused, borrowed


def rule_state(rows, wins):
    """rows = 지난 회차 규칙 기록 [{target_round, payload}], wins = {회차: 당첨번호 set} → (avoid 켬, prefer 켬, 표) — 순수 함수"""
    done = sorted((r for r in rows if r["target_round"] in wins), key=lambda r: r["target_round"])[-RULE_ROUNDS:]

    def rate(key):
        n = sum(len(r["payload"][key]) for r in done)
        return (sum(len(set(r["payload"][key]) & wins[r["target_round"]]) for r in done) / n) if n else None
    t = {k: rate(k) for k in ("avoided", "kept", "preferred", "others")}
    t["rounds"] = len(done)
    if len(done) < RULE_ROUNDS:
        return True, True, t
    avoid_on = not (t["avoided"] is not None and t["kept"] is not None and t["avoided"] > t["kept"])
    prefer_on = not (t["preferred"] is not None and t["others"] is not None and t["preferred"] < t["others"])
    return avoid_on, prefer_on, t


def publish(url, key, dry_run=False):
    import requests
    import research_popularity as pop          # 읽어 쓰기만 (② 수정 금지)

    db = pop.Db(url, key)
    base = url.rstrip("/") + "/rest/v1/"

    def get(t, params):
        r = requests.get(base + t, params=params, headers=db.h, timeout=60)
        r.raise_for_status()
        return r.json()

    w = get("lotto_winning_numbers", {"select": "round,draw_date", "order": "round.desc", "limit": "1"})[0]
    target = w["round"] + 1
    now = datetime.now(timezone.utc)
    deadline = pop.sales_deadline(w["draw_date"], w["round"])
    if now >= deadline:
        print(f"{target}회 판매 마감 뒤 — 등록하지 않음")
        return None
    if get("research_predictions", {"select": "sets", "algorithm": f"eq.{ALGO}", "target_round": f"eq.{target}", "limit": "1",
                                    **({"version": f"eq.{VERSION}"} if target in REDO_ROUNDS else {})}):
        print(f"{target}회 반대로세트 — 이미 등록")
        return None

    def reg(algo, extra=None):
        r = get("research_predictions", {"select": "sets,version", "algorithm": f"eq.{algo}", "target_round": f"eq.{target}",
                                         "order": "generated_at.desc", "limit": "1", **(extra or {})})
        return r[0]["sets"] if r else None

    a = get("research_results", {"select": "payload", "research_type": "eq.briefing_alloc", "target_round": f"eq.{target}", "limit": "1"})
    alloc = a[0]["payload"] if a else {"popularity": 4, "hypothesis": 1}
    if target in REDO_ROUNDS and not alloc.get("redo"):
        print(f"{target}회 몫을 새 기준으로 다시 정하기 전 — 등록하지 않음")
        return None
    n_sets = int(alloc.get("reverse", 3))   # 기본 3세트 · 성적이 좋으면 5세트 (research_council.allocation) — 몫만큼만 만든다
    popular, hyp = reg("popularity_pick"), reg("hypothesis_track", {"version": "like.7183*"})
    if not popular:
        print(f"{target}회 비인기 등록 대기(수 0시) — 등록하지 않음")
        return None
    groups = [popular[:int(alloc.get("popularity", 4))], []]   # 비인기 · 삼안엔진 (· 제미나이)
    for c in COUNCIL:
        s = reg(c)
        if not s:
            print(f"{target}회 삼안엔진({c}) 등록 대기 — 등록하지 않음")
            return None
        groups[1] += s[:int((alloc.get("council") or {}).get(c, 1))]
    if hyp:
        groups.append(hyp[:int(alloc.get("hypothesis", 1))])
    elif (now + timedelta(hours=9)).weekday() == 2:   # 수요일(KST) — 제미나이를 하루 더 기다림
        print(f"{target}회 제미나이 번호 대기 — 목요일부터는 비인기 · 삼안엔진만 보고 만듦")
        return None

    ht = reg("hypothesis_track", {"version": "eq.ht-1.0"}) or []   # 재료 — 예전 가설 트랙 5세트 (없으면 빼는 번호 없음)
    avoid = {x for s in ht for x in s}
    prefer = {x for s in (reg("no_overlap") or []) for x in s}     # 재료 — 안겹침 5세트 (없으면 한 자리도 무작위)
    # rv-1.6: 재료 규칙 켜고 끄기 — 지난 16회차 기록으로
    wins = {x["round"]: {x[f"num{i}"] for i in range(1, 7)} for x in get("lotto_winning_numbers", {
        "select": "round,num1,num2,num3,num4,num5,num6", "order": "round.desc", "limit": "40"})}
    hist = get("research_results", {"select": "target_round,payload", "research_type": f"eq.{RULES_TYPE}",
                                    "target_round": f"lt.{target}", "order": "target_round.desc", "limit": "40"})
    avoid_on, prefer_on, table = rule_state(hist, wins)
    print(f"재료 규칙 — ① 가설 트랙 빼기 {'켬' if avoid_on else '끔'} · ② 안겹침 먼저 {'켬' if prefer_on else '끔'} (기록 {table['rounds']}회차 · {table})")
    _, raw_shared, raw_unused, _ = reverse_sets(groups, target, n_sets)
    rules = {"avoid_on": avoid_on, "prefer_on": prefer_on, "table": table,
             "avoided": [x for x in raw_shared if x in avoid], "kept": [x for x in raw_shared if x not in avoid],
             "preferred": [x for x in raw_unused if x in prefer], "others": [x for x in raw_unused if x not in prefer]}
    sets, shared, unused, borrowed = reverse_sets(groups, target, n_sets, avoid if avoid_on else (), prefer if prefer_on else ())
    print(f"재료(안겹침)가 고른 번호 {sorted(prefer)}" if prefer else "재료(안겹침) 등록 없음 — 한 자리도 무작위")
    print(f"재료(가설 트랙)가 고른 번호 {sorted(avoid)}" if avoid else "재료(가설 트랙) 등록 없음 — 빼는 번호 없음")
    print(f"{target}회 반대로세트 — 본 {sum(map(len, groups))}세트 · 공유 번호 {shared} · 선택 안 된 번호 {unused}" + (f" · 모자라 빌린 번호 {borrowed}" if borrowed else ""))
    print(" / ".join(" ".join(map(str, s)) for s in sets))
    if len(sets) < n_sets or dry_run:
        return sets
    db.upsert("research_predictions", [{
        "algorithm": ALGO, "version": VERSION, "target_round": target, "data_end_round": w["round"],
        "sets": sets, "generated_at": now.isoformat(), "deadline_at": deadline.isoformat(),
        "pre_deadline": True, "locked": True, "status": "pending"}],
        on_conflict="algorithm,version,target_round", ignore_duplicates=True)
    db.upsert("research_results", [{"research_type": RULES_TYPE, "model_version": VERSION, "training_end_round": w["round"],
                                    "target_round": target, "payload": rules}],
              on_conflict="research_type,model_version,training_end_round,target_round")
    return sets


def selfcheck():
    others = [[[1, 2, 3, 4, 5, 6], [3, 4, 11, 12, 13, 14]], [[1, 2, 7, 8, 9, 10]], [[11, 12, 13, 14, 15, 16]]]   # 3 · 4 는 한 묶음 안에서만 겹침
    sets, shared, unused, borrowed = reverse_sets(others, 1255)
    assert shared == [1, 2, 11, 12, 13, 14] and unused == list(range(17, 46)) and not borrowed   # 모두 나온 번호가 없어 두 묶음 이상으로
    _s, _sh, _, _ = reverse_sets([[[1, 2, 3, 4, 5, 6]], [[1, 2, 7, 8, 9, 10]], [[1, 11, 12, 13, 14, 15]]], 3)
    assert _sh == [1] and all(1 in s and 2 not in s for s in _s) and len(_s) == 5                  # 세 묶음 모두에 나온 번호만
    assert reverse_sets(others, 1255, avoid={1, 2, 11})[1] == [12, 13, 14] and reverse_sets(others, 1255, avoid=set(shared))[1] == shared   # 재료가 고른 공유 번호는 빠짐 · 다 빠지면 그대로
    assert sum(20 in x or 21 in x for x in reverse_sets(others, 1255, prefer={1, 20, 21})[0]) == 2   # 안겹침이 고른 '선택 안 된 번호'는 먼저 · 서로 다른 세트에
    assert reverse_sets(others, 1255, prefer={1})[0] == sets                                    # 그런 번호가 없으면 그대로
    # rv-1.6 규칙 켜고 끄기 — 16회차 전엔 켬 · 뺀 번호가 더 나오면 ① 끔 · 먼저 쓴 번호가 덜 나오면 ② 끔
    mk = lambda t, a, k, p, o: {"target_round": t, "payload": {"avoided": a, "kept": k, "preferred": p, "others": o}}
    w_ = {t: {1, 2, 3, 4, 5, 6} for t in range(100, 120)}
    assert rule_state([mk(t, [1], [40], [2], [41]) for t in range(100, 115)], w_)[:2] == (True, True)       # 15회차 — 아직 켬
    assert rule_state([mk(t, [1], [40], [2], [41]) for t in range(100, 116)], w_)[:2] == (False, True)      # 뺀 1 이 늘 나옴 → ① 끔
    assert rule_state([mk(t, [40], [1], [41], [2]) for t in range(100, 116)], w_)[:2] == (True, False)      # 먼저 쓴 41 이 안 나옴 → ② 끔
    shared_ = set(shared)
    assert len(sets) == 5 and sets == reverse_sets(others, 1255)[0]                      # 같은 회차 = 같은 결과
    for s in sets:
        assert len(set(s)) == 6 and 1 <= len(set(s) & shared_) <= 2 and all(x in shared_ or x >= 17 for x in s), s
    # 선택 안 된 번호가 모자라면 덜 쓰인 번호를 빌림
    full = [list(range(i, i + 6)) for i in range(1, 40, 6)] + [[1, 7, 13, 19, 25, 31]]   # 1~42 사용, 43·44·45 만 남음
    sets, shared, unused, borrowed = reverse_sets([full[:4], full[4:]], 7)
    assert unused == [43, 44, 45] and len(sets) == 5 and all(len(set(s)) == 6 for s in sets)
    flat = [x for s in sets for x in s if x not in shared]
    assert len(flat) == len(set(flat)) and {43, 44, 45} <= set(flat)                     # 나눠 담기 — 공유 번호 말고는 세트끼리 안 겹침
    print("reverse selfcheck ok")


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
