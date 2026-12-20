# -*- coding: utf-8 -*-
"""삼안엔진 발전 — 제미나이는 각 엔진의 '조수'다 (2026-12-15 사용자 결정) · 서버(GitHub Actions) 전용 저장

엔진마다 회차당 한 번:
  ▸ 후보가 있으면 — 실전 채점이 CAND_ROUNDS(16) 회차 쌓였는지 본다. 쌓였으면 후보의 세트당 맞은 개수가 지금 버전 이상일 때 새 버전으로 올리고
    (promoted), 아니면 버린다(dropped). 후보가 있는 동안은 조수를 부르지 않는다.
  ▸ 후보가 없으면 — 조수(제미나이)에게 그 엔진의 관점 · 지금 함수 · 되짚기 성적 · 최근 실전 결과를 주고, 같은 관점 안에서 고친 함수 하나를 받는다.
    받은 함수는 안전 검사 뒤 두 구간(51~300회 · 301회~최신)에 맞춰 보고, 두 구간 모두 지금 버전보다 좋아야 후보(candidate)가 된다. 아니면 탈락(rejected).
후보는 따로 등록하지 않는다 — 후보가 된 뒤 추첨된 회차에 후보 · 지금 함수를 그대로 대어 5세트 기준으로 비교한다.
조수가 답하지 못하면 아무것도 저장하지 않고 다음 실행에서 다시 부른다. 엔진의 관점은 lotto_council/state.ENGINES 에 고정.
읽기: lotto_winning_numbers · research_predictions (읽기 전용). 쓰기: research_results(council_evolve).

사용: python research_council_evolve.py --publish [--dry-run]   ·   --selfcheck
"""
import argparse
import os
import sys
from datetime import datetime, timezone

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "lotto_council"))
import sandbox  # noqa: E402
import state as S  # noqa: E402

SYSTEM = """당신은 로또 6/45 번호 엔진의 조수입니다. 엔진에는 정해진 '관점'이 있고, 당신은 그 관점 안에서만 함수를 고쳐 더 잘 맞게 만듭니다.
- 관점을 바꾸거나 다른 엔진의 재료를 중심으로 가져오지 마세요. 관점의 중심 재료를 더 잘 쓰는 방향으로 고칩니다.
- 고친 함수는 과거 두 구간(51~300회 · 301회~최신)에 그대로 맞춰 보고, 두 구간 모두 지금 함수보다 세트당 맞은 개수가 높아야 채택됩니다.
  한 구간에 맞춰 숫자를 다듬은 함수는 다른 구간에서 떨어집니다. 계수는 적게, 이유를 설명할 수 있는 값으로.
- 형식: def predict(history) — history = [((n1..n6 오름차순), bonus), ...] (1회부터, 맨 뒤가 직전 회차). 반환 = 5세트, 각 세트는 1~45 서로 다른 6개.
- 표준 라이브러리 중 random · math · collections · itertools · statistics · functools · bisect · heapq 만 import 할 수 있습니다.
  class · try · with · global · 밑줄로 시작하는 속성 · open/eval/exec/getattr/type 은 쓸 수 없습니다. 무작위는 random.Random(len(history)) 로 고정.
  호출 한 번이 0.2초 안에 끝나야 합니다 (1,200회차를 차례로 돌립니다).
- [연구소 기록]에 지난 시도와 채점 결과가 있으면 꼭 읽고, 탈락한 방향을 되풀이하지 마세요. 통했던 부분은 이어 가세요.
- observe 에는 최근 실전 결과 · 지난 시도에서 관찰한 것을 한국어 한두 문장으로, code 에는 함수가 든 파이썬 코드 전체를,
  reason 에는 무엇을 왜 고쳤는지 한국어 두세 문장으로 적습니다."""
SCHEMA = {"type": "object", "properties": {"observe": {"type": "string"}, "code": {"type": "string"}, "reason": {"type": "string"}},
          "required": ["observe", "code", "reason"]}


def spans_for(n):
    return [[a, n if b is None else b] for a, b in S.SPANS]


def better(new, cur):
    """두 구간 모두 세트당 맞은 개수가 지금 버전보다 높은가 (순수 함수)"""
    return all(x["avg"] > y["avg"] for x, y in zip(new, cur))


def real_record(regs, wins, algo, from_round):
    """실전 성적 — from_round 부터 추첨된 회차의 (회차 수, 세트당 맞은 개수). regs = 그 algorithm 의 등록 행들"""
    hits = sets = rounds = 0
    for r in regs:
        t = r["target_round"]
        if r["algorithm"] != algo or t < from_round or t not in wins:
            continue
        rounds += 1
        for s in r["sets"]:
            hits += len(set(s) & wins[t])
            sets += 1
    return rounds, (hits / sets if sets else 0.0)


def decide(cand_rec, cur_rec):
    """후보 기간이 찼을 때 — 'promoted' | 'dropped' | None(아직)"""
    if cand_rec[0] < S.CAND_ROUNDS:
        return None
    return "promoted" if cand_rec[1] >= cur_rec[1] else "dropped"


def lab_lines(rows):
    """연구소 기록 → 조수에게 줄 줄들 (최근 6건, 순수 함수)"""
    out = []
    for r in rows[-6:]:
        p = r.get("payload") or {}
        bt = p.get("backtest") or {}
        nums = ""
        if bt.get("cur") and bt.get("new"):
            nums = " · 채점(51~300회 / 301회~): 지금 " + " / ".join(f"{x['avg']:.3f}" for x in bt["cur"]) + " → 고친 안 " + " / ".join(f"{x['avg']:.3f}" for x in bt["new"])
        out.append(f"- {r['target_round']}회 [{p.get('status')}] {p.get('reason') or p.get('note') or ''}{nums}"[:420])
    return out


def prompt_for(name, view, st, cur_bt, draws, rounds, recent, lab=()):
    L = [f"[엔진] {name} 엔진 · 지금 버전 {st['cur_ver']}", f"[관점] {view}", "",
         "[지금 함수]", st["cur_code"], "",
         f"[지금 함수의 되짚기 성적 — 세트당 맞은 개수 (우연 0.800) · 3개 이상 맞은 세트]",
         f"- 51~300회: {cur_bt[0]['avg']:.3f} · {cur_bt[0]['ge3']}세트 / {cur_bt[0]['sets']}",
         f"- 301~{rounds[-1]}회: {cur_bt[1]['avg']:.3f} · {cur_bt[1]['ge3']}세트 / {cur_bt[1]['sets']}", "",
         "[최근 실전 — 회차: 당첨번호 + 보너스 → 이 엔진 5세트가 맞힌 개수]"]
    L += recent or ["- (아직 없음)"]
    L += ["", "[연구소 기록 — 지난 시도와 결과]"] + (list(lab) or ["- (아직 없음)"])
    L += ["", "[최근 30회 당첨번호 + 보너스 (오래된 것부터)]"]
    L += [f"- {r}회: {' '.join(map(str, d[:6]))} + {d[6]}" for r, d in zip(rounds[-30:], draws[-30:])]
    L += ["", "위 관점 안에서 고친 predict 함수 하나를 내 주세요."]
    return "\n".join(L)


def publish(url, key, dry_run=False):
    import requests
    from research_region_worker import Db

    db = Db(url, key)
    base = url.rstrip("/") + "/rest/v1/"

    def get(t, params):
        r = requests.get(base + t, params=params, headers=db.h, timeout=60)
        r.raise_for_status()
        return r.json()

    wins_rows = db.select_all("lotto_winning_numbers", {"select": "round,num1,num2,num3,num4,num5,num6,bonus", "order": "round.asc"})
    rounds = [w["round"] for w in wins_rows]
    draws = [sorted(w[f"num{i}"] for i in range(1, 7)) + [w["bonus"]] for w in wins_rows]
    wins = {w["round"]: set(d[:6]) for w, d in zip(wins_rows, draws)}
    latest, target = rounds[-1], rounds[-1] + 1
    now = datetime.now(timezone.utc)
    states = S.load_states(get)
    regs = get("research_predictions", {"select": "algorithm,version,target_round,sets", "algorithm": "like.council_*", "order": "target_round.asc", "limit": "2000"})

    def save(k, payload):
        print(f"{target}회 {k} — {payload['status']} {payload.get('version', '')}: {payload.get('reason') or payload.get('note') or ''}"[:300])
        if not dry_run:
            db.upsert("research_results", [{"research_type": "council_evolve", "model_version": k, "training_end_round": latest,
                                            "target_round": target, "payload": dict(payload, engine=k, at=now.isoformat())}],
                      on_conflict="research_type,model_version,training_end_round,target_round")

    for k, _ver, _fname, name, view in S.ENGINES:
        if k != "council_muse":   # 2026-12-20 — 지피티 · 클로드 엔진은 없앰(등록 중단), 조수는 뮤즈만
            continue
        st = states[k]
        if get("research_results", {"select": "id", "research_type": "eq.council_evolve", "model_version": f"eq.{k}", "target_round": f"eq.{target}", "limit": "1"}):
            print(f"{target}회 {k} — 이번 회차는 이미 처리함")
            continue
        if st["cand"]:
            c = st["cand"]
            # 후보가 된 뒤 추첨된 회차에 두 함수를 그대로 대어 본다 (함수는 그 전에 고정됐으므로 실전과 같다 · 5세트 기준)
            i0 = rounds.index(c["from_round"]) if c["from_round"] in rounds else len(rounds)
            def rec_of(code):
                if i0 >= len(rounds):
                    return (0, 0.0)
                return (len(rounds) - i0, sandbox.run(code, "backtest", draws, [[i0, len(rounds)]])["spans"][0]["avg"])
            cand_rec, cur_rec = rec_of(c["code"]), rec_of(st["cur_code"])
            d = decide(cand_rec, cur_rec)
            if d is None:
                print(f"{target}회 {k} — 후보 {c['ver']} 실전 {cand_rec[0]}/{S.CAND_ROUNDS}회차 (후보 {cand_rec[1]:.2f} · 지금 {cur_rec[1]:.2f})")
                continue
            save(k, {"status": d, "version": c["ver"], "code": c["code"], "base_version": st["cur_ver"],
                     "real": {"rounds": cand_rec[0], "cand_avg": round(cand_rec[1], 3), "cur_avg": round(cur_rec[1], 3)},
                     "note": f"실전 {cand_rec[0]}회차 — 후보 {cand_rec[1]:.2f}개 · 지금 버전 {cur_rec[1]:.2f}개"})
            continue
        # 후보 없음 → 조수에게 고친 안을 받는다
        sp = spans_for(len(draws))
        cur_bt = sandbox.run(st["cur_code"], "backtest", draws, sp)["spans"]
        recent = []
        for r in [x for x in regs if x["algorithm"] == k and x["target_round"] in wins][-8:]:
            t = r["target_round"]
            recent.append(f"- {t}회: {' '.join(map(str, sorted(wins[t])))} + {draws[rounds.index(t)][6]} → {' · '.join(str(len(set(s) & wins[t])) for s in r['sets'])}")
        try:
            import research_strategy_ai as A
            lab = get("research_results", {"select": "target_round,payload", "research_type": "eq.council_evolve", "model_version": f"eq.{k}",
                                           "order": "target_round.asc"})
            data, model, _ = A.ask_gemini(prompt_for(name, view, st, cur_bt, draws, rounds, recent, lab_lines(lab)), SYSTEM, SCHEMA)
        except Exception as e:   # 조수가 답하지 못함 — 저장하지 않고 다음 실행에서 다시
            print(f"{target}회 {k} — 조수(제미나이) 답 없음: {type(e).__name__} {str(e)[:150]}")
            continue
        code, reason, observe = str(data.get("code") or ""), str(data.get("reason") or "")[:600], str(data.get("observe") or "")[:400]
        ver = S.next_version(st["cur_ver"])
        try:
            new_bt = sandbox.run(code, "backtest", draws, sp)["spans"]
        except Exception as e:
            save(k, {"status": "rejected", "version": ver, "reason": reason, "observe": observe, "note": f"돌리지 못함 — {str(e)[:200]}", "model": model})
            continue
        bt = {"cur": [{"avg": round(x["avg"], 4), "ge3": x["ge3"]} for x in cur_bt], "new": [{"avg": round(x["avg"], 4), "ge3": x["ge3"]} for x in new_bt]}
        if better(new_bt, cur_bt):
            save(k, {"status": "candidate", "version": ver, "code": code, "reason": reason, "observe": observe, "base_version": st["cur_ver"],
                     "from_round": target, "backtest": bt, "model": model})
        else:
            save(k, {"status": "rejected", "version": ver, "reason": reason, "observe": observe, "backtest": bt, "model": model,
                     "note": "두 구간 모두에서 지금 버전을 넘지 못함"})


def selfcheck():
    sandbox.selfcheck()
    S.selfcheck()
    assert better([{"avg": 0.85}, {"avg": 0.86}], [{"avg": 0.84}, {"avg": 0.85}])
    assert not better([{"avg": 0.90}, {"avg": 0.80}], [{"avg": 0.84}, {"avg": 0.85}])          # 한 구간만 좋으면 탈락
    wins = {10: {1, 2, 3, 4, 5, 6}, 11: {7, 8, 9, 10, 11, 12}}
    regs = [{"algorithm": "e", "target_round": 10, "sets": [[1, 2, 3, 40, 41, 42], [7, 8, 9, 10, 11, 12]]},
            {"algorithm": "e", "target_round": 11, "sets": [[7, 8, 30, 31, 32, 33]]},
            {"algorithm": "e", "target_round": 12, "sets": [[1, 2, 3, 4, 5, 6]]}]                    # 12회는 추첨 전 — 안 셈
    assert real_record(regs, wins, "e", 10) == (2, 5 / 3) and real_record(regs, wins, "e", 11) == (1, 2.0)
    _l = lab_lines([{"target_round": 1255, "payload": {"status": "rejected", "reason": "고정수 2개", "backtest": {
        "cur": [{"avg": 0.847}, {"avg": 0.853}], "new": [{"avg": 0.81}, {"avg": 0.86}]}}}])
    assert _l == ["- 1255회 [rejected] 고정수 2개 · 채점(51~300회 / 301회~): 지금 0.847 / 0.853 → 고친 안 0.810 / 0.860"], _l
    assert decide((15, 1.0), (15, 0.5)) is None and decide((16, 0.9), (16, 0.9)) == "promoted" and decide((16, 0.7), (16, 0.9)) == "dropped"
    assert sandbox.check(S.file_code(S.ENGINES[0][2])) is None, "지금 함수도 안전 검사를 통과해야 함"
    print("evolve selfcheck ok")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--publish", action="store_true")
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
    publish(url, key, a.dry_run)


if __name__ == "__main__":
    main()
