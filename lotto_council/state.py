# -*- coding: utf-8 -*-
"""삼안엔진의 지금 버전 · 후보 — research_results(council_evolve) 기록에서 읽는다 (research_council.py · research_council_evolve.py 가 같이 씀)

기록 한 줄 = 엔진 하나의 한 회차 결정. payload.status:
  candidate = 조수(제미나이) 안이 두 구간 채점을 통과해 후보로 나란히 등록되기 시작   rejected = 채점 탈락
  promoted  = 후보가 실전 CAND_ROUNDS 회차에서 지금 버전 이상 → 새 버전               dropped  = 후보가 실전에서 밀려 버림
"""
import os

HERE = os.path.dirname(os.path.abspath(__file__))
CAND_ROUNDS = 16         # 후보 기간 (2026-12-15 사용자 결정: 8 → 16회차 — 실전에서 망가지지 않는지 보는 안전 확인)
SPANS = ((50, 300), (300, None))   # 두 구간 채점: 51~300회 · 301회~최신 (0부터 세는 자리)
# (엔진 key = 장부 algorithm, 처음 버전, 처음 함수 파일, 이름, 관점 — 조수는 이 관점 밖으로 나가지 않는다)
ENGINES = [
    ("council_muse", "muse-2", "muse_2_보너스_역전_단순.py", "뮤즈",
     "보너스 역전 — 보너스로 자주 뽑혔지만 본번호로는 덜 나온 번호가 다음 본번호로 넘어온다. 직전 보너스와 자주 같이 나온 번호는 깎는다. 보너스 번호의 기록이 중심 재료다."),
    ("council_gpt", "gpt-1", "gpt_1_공백기간_재등장.py", "지피티",
     "생존분석 — 번호마다 마지막으로 나온 뒤 쉰 기간을 보고, 과거에 같은 기간을 쉰 번호가 바로 다음 회차에 나온 비율로 점수를 매긴다. 미출현 기간이 중심 재료다."),
    ("council_claude", "claude-2", "claude_2_끝수_궁합.py", "클로드",
     "끝수 흐름 + 궁합 — 최근에 자주 나온 끝수(일의 자리)의 번호를 씨앗으로 잡고, 그 번호와 역대 자주 같이 나온 번호로 채운다. 끝수와 동반 출현이 중심 재료다."),
]


def file_code(fname):
    with open(os.path.join(HERE, "proposals", fname), encoding="utf-8") as f:
        return f.read()


def next_version(ver):
    """'muse-2' → 'muse-3'"""
    name, n = ver.rsplit("-", 1)
    return f"{name}-{int(n) + 1}"


def engine_state(rows, base_ver, base_code):
    """그 엔진의 기록(오래된 것부터) → {cur_ver, cur_code, cand: None | {ver, code, from_round}} (순수 함수)"""
    st = {"cur_ver": base_ver, "cur_code": base_code, "cand": None}
    for r in rows:
        p = r.get("payload") or {}
        s = p.get("status")
        if s == "candidate":
            st["cand"] = {"ver": p["version"], "code": p["code"], "from_round": p["from_round"]}
        elif s == "promoted":
            st.update(cur_ver=p["version"], cur_code=p["code"], cand=None)
        elif s == "dropped":
            st["cand"] = None
    return st


def load_states(get):
    """get(table, params) → {엔진 key: 상태}"""
    out = {}
    for key, ver, fname, _name, _view in ENGINES:
        rows = get("research_results", {"select": "target_round,payload", "research_type": "eq.council_evolve", "model_version": f"eq.{key}",
                                        "order": "target_round.asc"})
        out[key] = engine_state(rows, ver, file_code(fname))
    return out


def selfcheck():
    assert next_version("muse-2") == "muse-3"
    rows = [{"payload": {"status": "rejected"}},
            {"payload": {"status": "candidate", "version": "muse-3", "code": "C3", "from_round": 1260}}]
    st = engine_state(rows, "muse-2", "C2")
    assert st["cur_ver"] == "muse-2" and st["cand"]["ver"] == "muse-3"
    st = engine_state(rows + [{"payload": {"status": "promoted", "version": "muse-3", "code": "C3"}}], "muse-2", "C2")
    assert st == {"cur_ver": "muse-3", "cur_code": "C3", "cand": None}
    st = engine_state(rows + [{"payload": {"status": "dropped", "version": "muse-3"}}], "muse-2", "C2")
    assert st["cur_ver"] == "muse-2" and st["cand"] is None
    print("state selfcheck ok")


if __name__ == "__main__":
    selfcheck()
