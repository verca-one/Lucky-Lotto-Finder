"""
AI 전략기획부 (sa-1.1 · Claude · Gemini) — 회차 검증 결과를 읽고 다음 연구 '방향'만 제시한다

  · AI 가 하는 일: 매일 오후 5시(KST) — 방향 1~5개(제목·이유) + 새 가설 20개 + 이전 가설을 보충한 응용 가설 10개
    (조건·결과·기대 방향은 가설 공장 어휘에서만). 이미 있는 가설과 겹치는 제안은 빼고 저장한다.
    목표: 맞힐 확률을 높일 수 있는 가설 — 비서가 검정과 함께 '가설 모의'(그대로 따라 골랐다면 더 맞았나)로 확인한다
  · AI 가 못 하는 일: 번호·명당·장부·엔진에 접근하거나 바꾸는 것. AI 에게는 도구가 없고, 응답은 정해진 JSON 형식으로만 받아
    strategy_directions · strategy_hypotheses(제안 상태)에만 저장한다. 검증·유지·폐기는 비서(research_hypothesis_factory.py)가 한다.
  · 연결된 AI: ANTHROPIC_API_KEY → Claude(claude-opus-5-5), GEMINI_API_KEY → Gemini(gemini-3.8-flash).
    키가 있는 AI 마다 회차당 1번씩 제안 (둘 다 있으면 같은 자료로 각각 제안 → 검증 통과율로 비교). 키가 하나도 없으면 건너뜀.
입력: 최신 회차 검증 보고(round_debrief) 검수 문장 · 지금까지의 가설과 판정 — 저장된 수치만. 외부 사이트 접속 없음.

사용: python research_strategy_ai.py [--dry-run]   (드라이런: AI 호출 없이 보낼 내용만 출력)
"""

import argparse
import json
from datetime import datetime, timedelta, timezone
import os
import re
import sys
import threading
import time

import research_hypothesis_factory as F
import research_pension as PN
import research_speetto as SP
import research_review_worker as R

VERSION = "sa-1.4"
CLAUDE_MODEL = "claude-opus-5-5"
GEMINI_MODEL = "gemini-3.8-flash"   # 무료 등급 있음 (ai.google.dev 요금표)
# 3.8 Flash 가 붐빔(503) · 한도(무료 하루 20번) · 시간 초과면 한도가 따로인 Flash Lite(무료 하루 500번)로 (2026-12-02:
# 12/01 하루 62번 불러 답 0건 — 연금 추리가 매번 420초 시간 초과, 재시도로 하루 한도 초과)
GEMINI_FALLBACK = "gemini-3.5-flash-lite"
GEMINI_MODELS = (GEMINI_MODEL, GEMINI_FALLBACK)
MAX_DIRECTIONS = 5
DAILY_HYPS = 20           # AI 마다 하루 새 가설 수
DAILY_APPLIED = 10        # AI 마다 하루 응용 가설 수 (이전 가설에 조건 보충·결과 변경)
DAILY_STORE = 10          # AI 마다 하루 판매점 가설 수 (명당 — 지방장 기대보다 1등이 더 나오는 판매점 조건)
FOCUS = ["popularity", "calendar", "sales", "numbers", "stores", "pension", "speetto"]
DAILY_PENSION = 10
DAILY_PENSION_STORE = 5
DAILY_SPEETTO = 8

SYSTEM = """당신은 로또 연구팀의 'AI 전략기획부'입니다. 역할은 다음 주에 검증할 연구 방향을 제시하는 것뿐입니다.
번호를 추천하거나 결과를 예측하지 않습니다. 제시한 가설은 비서가 과거 데이터로 엄격히 검정합니다
(발견 구간 269~1000회 → 확인 구간 1001회~ → 다중 비교 보정 → 통과 후 새 회차 추적).

알아야 할 사실:
- 추첨은 무작위라 당첨번호 자체를 맞히는 가설은 통과하기 매우 어렵습니다. 모든 조합의 1등 확률은 같습니다.
- 진짜 패턴이 나올 수 있는 곳은 사람의 구매 행동이 반영되는 결과입니다: 당첨자 쏠림(R1~R4), 수동 비율, 1등 판매점 지역.
- 이미 기각·폐기된 가설과 같은 것은 다시 내지 마세요. 판정 보류나 통과한 가설과 이어지는 방향은 좋습니다.
- 조건·결과·기대 방향은 주어진 목록의 키에서만 고릅니다. 목록에 없는 것은 쓰지 마세요.
- 조건을 두 개 겹치고 싶으면 condition2 에 두 번째 조건을 넣으세요 (아니면 "none"). 두 조건 가설은 기준이 더 엄격합니다.
- 비서가 따로 하는 일: 아깝게 기각된 가설에 조건 보태기(보충회생), 탈락 뒤 새 회차로 재검정(회생),
  최근 100회에서만 보이는 효과 임시 채택(임시 일부 발췌), 통과 가설의 다른 결과로 응용 — 같은 것을 중복 제안하지 마세요.

목표는 '맞힐 확률을 높이는 것'입니다. 비서는 가설을 검정하고, 번호 특징 가설은 '그대로 따라 번호를 골랐다면
5등 이상이 무작위보다 많았나'를 모의(시뮬레이션)로 확인합니다. 당첨자 쏠림 가설은 당첨 시 나눠 갖는 몫과 관련됩니다.

오늘의 방향을 1~5개 내고, 방향마다 이유(왜 유망한지, 지난 결과의 어떤 수치를 근거로 했는지)를 한국어로 짧게 쓰세요.
1) 새 가설: 모든 방향을 합쳐 20개 (directions[].hypotheses). 이미 목록에 있는 조합(진행 중이든 기각이든)은 고르지 마세요.
2) 응용 가설: 10개 (applied). 목록에 있는 이전 가설 하나를 parent_code 로 정확히 적고, 그 가설에 조건을 보태거나(condition2)
   결과를 바꿔서(outcome) 새 조합을 만드세요. 아깝게 기각된 가설(p 가 작았던 것)을 보충하는 쪽이 좋습니다.
3) 판매점 가설: 10개 (store_direction). 명당 추천이 매주 같아 '어떤 판매점에서 다음 회차 1등이 지방장 기대보다 더 나오나'를
   판매점 조건 목록(store:)에서 고르세요. 지방장 기대 = 그 판매점의 최근 가중 1·2등 이력이라, 이력만으로 설명되는 것은 통과하지 못합니다.
   제목·이유를 쓰고, 조건 2개를 겹쳐도 됩니다(condition2). 이미 있는 store: 조합은 고르지 마세요.
매일 일하므로, 어제까지의 판정과 모의 결과를 보고 아직 안 가 본 쪽을 탐색하세요.

가설 트랙(실전 부서)도 당신의 가설을 씁니다 — 검정 통과를 기다리지 않고, 최근 200회에서 방향이 맞은 가설을 바로
다음 회차 번호·명당 고르기에 쓰고, 실전에서 맞히면 힘을 키웁니다. 그래서:
- 새 가설 20개 중 최소 6개는 당첨번호 특징 결과(win_sum · win_odd · win_consec · win_low · win_high40)로 내세요.
  가설 트랙이 이 가설로 번호 조합의 특징을 직접 고릅니다.
- 판매액 조건(sales_surge · sales_drop)은 추첨이 끝나야 알 수 있어 가설 트랙이 쓰지 못합니다. 되도록 추첨 전에 알 수 있는
  조건(회차·날짜·계절·직전 회차 결과)을 쓰세요."""


def schema():
    return {
        "type": "object",
        "properties": {
            "directions": {
                "type": "array",
                "items": {
                    "type": "object",
                    "properties": {
                        "title": {"type": "string"},
                        "rationale": {"type": "string"},
                        "focus": {"type": "string", "enum": FOCUS},
                        "hypotheses": {
                            "type": "array",
                            "items": {
                                "type": "object",
                                "properties": {
                                    "condition": {"type": "string", "enum": list(F.CONDITIONS)},
                                    "condition2": {"type": "string", "enum": list(F.CONDITIONS) + ["none"]},
                                    "outcome": {"type": "string", "enum": list(F.OUTCOMES)},
                                    "expect": {"type": "string", "enum": list(F.EXPECT)},
                                },
                                "required": ["condition", "condition2", "outcome", "expect"],
                                "additionalProperties": False,
                            },
                        },
                    },
                    "required": ["title", "rationale", "focus", "hypotheses"],
                    "additionalProperties": False,
                },
            },
            "store_direction": {
                "type": "object",
                "properties": {
                    "title": {"type": "string"},
                    "rationale": {"type": "string"},
                    "hypotheses": {
                        "type": "array",
                        "items": {
                            "type": "object",
                            "properties": {
                                "condition": {"type": "string", "enum": list(F.H.STORE_CONDITIONS)},
                                "condition2": {"type": "string", "enum": list(F.H.STORE_CONDITIONS) + ["none"]},
                                "outcome": {"type": "string", "enum": list(F.H.STORE_OUTCOMES)},
                                "expect": {"type": "string", "enum": list(F.EXPECT)},
                            },
                            "required": ["condition", "condition2", "outcome", "expect"],
                            "additionalProperties": False,
                        },
                    },
                },
                "required": ["title", "rationale", "hypotheses"],
                "additionalProperties": False,
            },
            "applied": {
                "type": "array",
                "items": {
                    "type": "object",
                    "properties": {
                        "parent_code": {"type": "string"},
                        "condition": {"type": "string", "enum": list(F.CONDITIONS)},
                        "condition2": {"type": "string", "enum": list(F.CONDITIONS) + ["none"]},
                        "outcome": {"type": "string", "enum": list(F.OUTCOMES)},
                        "expect": {"type": "string", "enum": list(F.EXPECT)},
                    },
                    "required": ["parent_code", "condition", "condition2", "outcome", "expect"],
                    "additionalProperties": False,
                },
            },
        },
        "required": ["directions", "applied", "store_direction"],
        "additionalProperties": False,
    }


def context(db, latest):
    deb = db.get("research_results", {"select": "payload->audit,payload->round", "research_type": "eq.round_debrief",
                                      "model_version": "eq.db-1.0", "order": "training_end_round.desc", "limit": "1"})
    audit = (deb[0].get("audit") or {}) if deb else {}
    try:
        hyps = db.get("strategy_hypotheses", {"select": "code,statement,status,verdict,simulation", "order": "created_at"})
    except RuntimeError:
        hyps = db.get("strategy_hypotheses", {"select": "code,statement,status,verdict", "order": "created_at"})
    lines = [f"최신 추첨 회차: {latest}회", "", "[조건 목록]"]
    lines += [f"- {k}: {v}" for k, v in F.CONDITIONS.items()]
    lines += ["", "[결과 목록]"] + [f"- {k}: {v}" for k, v in F.OUTCOMES.items()]
    lines += ["", "[판매점 조건 목록 — store_direction 용]"] + [f"- {k}: {v}" for k, v in F.H.STORE_CONDITIONS.items()]
    lines += ["", "[판매점 결과 목록]"] + [f"- {k}: {v}" for k, v in F.H.STORE_OUTCOMES.items()]
    lines += ["", "[기대 방향] higher=높다, lower=낮다", "", "[지난 회차 검증 보고 — 검수 문장]"]
    lines += [f"- {x}" for x in (audit.get("analyst") or []) + (audit.get("mathematician") or [])] or ["- (없음)"]
    # 살아있는 가설은 판정까지, 기각·폐기·데이터 미확보는 코드만 (다시 내지 말라는 표시 — 보내는 자료가 쌓이지 않게)
    closed = {"rejected", "discarded", "unsupported"}
    live = [h for h in hyps if h["status"] not in closed]
    dead = [h["code"] for h in hyps if h["status"] in closed]
    lines += ["", "[진행 중 · 통과 · 유지 가설과 판정]"]
    lines += [f"- [{h['status']}] {h['code']} — {h['statement']} — {h.get('verdict') or ''}"
              + (f" — 모의: {(h.get('simulation') or {}).get('note')}" if (h.get('simulation') or {}).get('note') else "")
              for h in live] or ["- (없음)"]
    lines += ["", f"[기각·폐기된 조합 {len(dead)}개 — 다시 제안하지 말 것]", ", ".join(dead) or "(없음)"]
    # AI 브리핑전담부서(sr-1.0) 보완 지시 — 보완할 곳을 시험할 수 있는 가설을 우선 제안
    try:
        sr = db.get("research_results", {"select": "payload->round,payload->summary,payload->rules,payload->desk",
                                         "research_type": "eq.set_review", "model_version": "eq.sr-1.0",
                                         "order": "target_round.desc", "limit": "1"})
    except RuntimeError:
        sr = []
    if sr:
        s = sr[0]
        lines += ["", f"[AI 브리핑전담부서 보완 지시 — {s.get('round')}회 추천번호 복기 · 보완할 곳을 시험하는 가설을 우선 제안]",
                  f"- 요약: {s.get('summary') or ''}"]
        lines += [f"- 보완 규칙: {r.get('statement')} ({r.get('feature')}:{r.get('expect')})" for r in s.get("rules") or []]
        lines += [f"- {k}: {m.get('improve')}" for k, m in (s.get("desk") or {}).items() if "특별히 없음" not in (m.get("improve") or "")]
    return "\n".join(lines)


class AiFailed(Exception):
    pass


def _strip_additional(x):
    """Gemini 스키마용: additionalProperties 제거 (지원 범위가 달라 제외)"""
    if isinstance(x, dict):
        return {k: _strip_additional(v) for k, v in x.items() if k != "additionalProperties"}
    if isinstance(x, list):
        return [_strip_additional(v) for v in x]
    return x


def ask_claude(prompt, system=None, sch=None):
    """→ (데이터, 모델, 사용량). 거절·오류는 AiFailed"""
    import anthropic
    client = anthropic.Anthropic(timeout=240, max_retries=1)  # 응답 없으면 4분에 끊음 (기본 10분 × 3번)
    try:
        resp = client.beta.messages.create(
            model=CLAUDE_MODEL,
            max_tokens=16000,
            system=system or SYSTEM,
            messages=[{"role": "user", "content": prompt}],
            output_config={"effort": "medium", "format": {"type": "json_schema", "schema": sch or schema()}},
            betas=["server-side-fallback-2026-07-01"],
            fallbacks="default",
        )
    except anthropic.APIStatusError as e:
        raise AiFailed(f"Claude API 오류 {e.status_code}") from e
    except anthropic.APIConnectionError as e:
        raise AiFailed("Claude API 연결 실패") from e
    usage = {"input_tokens": resp.usage.input_tokens, "output_tokens": resp.usage.output_tokens}
    if resp.stop_reason == "refusal":
        raise AiFailed("Claude 가 응답을 거절함")
    text = next(b.text for b in resp.content if b.type == "text")
    return json.loads(text), resp.model, usage


GEMINI_DEADLINE = 420  # 초 — 이 안에 답이 없으면 실패로 (기본 규칙으로 대체). 잘 될 때도 한 번에 5~6분 걸림 (11-19)


def _within(sec, fn):
    """fn() 을 sec 초 안에 끝내지 못하면 TimeoutError. SDK timeout 은 바이트가 조금씩 오면 안 끊겨서
    2026-11-21 제미나이(스피또 프롬프트)가 27분 동안 매달려 서버 작업이 통째로 취소됨"""
    box = {}

    def run():
        try:
            box["v"] = fn()
        except BaseException as e:  # 호출한 쪽에서 그대로 다시 던짐
            box["e"] = e
    t = threading.Thread(target=run, daemon=True)  # daemon: 매달린 호출이 프로세스 종료를 막지 않게
    t.start()
    t.join(sec)
    if t.is_alive():
        raise TimeoutError(f"{sec}초 안에 응답 없음")
    if "e" in box:
        raise box["e"]
    return box["v"]


# 제미나이가 못 답한 주에 사람이 시켜 다른 AI 가 대신 쓴 답 (2026-11-27 사용자 지시 — 1252회 주만 Claude 대행).
#   valid_until 이 지나면 무시한다 → 다음 주부터는 제미나이가 스케줄대로. 모델 이름에 gemini 를 넣어 '오늘 이미 제안' 판단이 그대로 동작하게 한다.
MANUAL_ANSWERS = os.path.join(os.path.dirname(os.path.abspath(__file__)), "research_ai_manual.json")


def manual_answer(system, path=None, now=None):
    """대신 쓴 답 — (답, 모델 이름) 또는 None. 어느 몫인지는 system 글로 가린다 (전략 방향 · 연금 · 스피또 가설 · 스피또 당첨점 추리)"""
    kind = "direction" if system in (None, SYSTEM) else "pension" if system == PENSION_SYSTEM else "speetto" if system == SPEETTO_SYSTEM         else "speetto_infer" if system == SP.INFER_SYSTEM else None
    if kind is None:
        return None
    try:
        with open(path or MANUAL_ANSWERS, encoding="utf-8") as f:
            d = json.load(f)
        if (now or datetime.now(timezone.utc)) >= datetime.fromisoformat(d["valid_until"]):
            return None
        ans = d["answers"].get(kind)
    except (OSError, ValueError, KeyError, TypeError):
        return None
    return (ans, f"{d.get('model') or d.get('by')} (gemini 대행)") if isinstance(ans, dict) else None


def ask_gemini(prompt, system=None, sch=None):
    """Gemini Interactions API (google-genai). → (데이터, 모델, 사용량)"""
    man = manual_answer(system)
    if man:
        print(f"대신 쓴 답 파일을 씀 — {man[1]}")
        return man[0], man[1], {"manual": True}
    from google import genai
    raw = os.environ["GEMINI_API_KEY"]
    m = re.search(r"AIza[0-9A-Za-z_\-]{35}", raw)   # 붙여넣기 때 섞인 보이지 않는 문자·중복 제거
    client = genai.Client(api_key=m.group(0) if m else raw.strip(), http_options={"timeout": GEMINI_DEADLINE * 1000})
    errs = []
    for model in GEMINI_MODELS:
        try:
            text = gemini_stream(client, model, system or SYSTEM, _strip_additional(sch or schema()), prompt, GEMINI_DEADLINE)
            if model != GEMINI_MODEL:
                print(f"[gemini] {GEMINI_MODEL} 실패 → {model} 로 답 받음", file=sys.stderr)
            return json.loads(text), model, {"input_tokens": None, "output_tokens": None}
        except Exception as e:  # SDK 예외 종류가 버전마다 달라 구글 오류 문장을 남김 (키처럼 보이는 문자열은 가림)
            msg = re.sub(r"AIza[0-9A-Za-z_\-]{20,}", "AIza***", str(e))[:400]
            print(f"[gemini] {model} 실패: {type(e).__name__} — {msg[:200]}", file=sys.stderr)
            errs.append(f"{model}: {type(e).__name__} — {msg}")
    raise AiFailed("Gemini API 오류: " + " | ".join(errs))


def gemini_stream(client, model, system, sch, prompt, deadline, thinking="low"):
    """답을 조금씩 받는 방식(스트리밍) · 생각 낮음 — 한 번에 받는 방식은 420초 시간 초과가 이어졌다 (7183 은 이 방식으로 답을 받음).
    Flash Lite 처럼 생각 설정이 없는 모델은 생각 설정 없이."""
    from google.genai import types
    extra = {"thinking_config": types.ThinkingConfig(thinking_level=thinking)} if thinking and "lite" not in model else {}
    cfg = types.GenerateContentConfig(system_instruction=system, response_mime_type="application/json", response_schema=sch, **extra)
    return _within(deadline, lambda: "".join(ch.text or "" for ch in client.models.generate_content_stream(model=model, contents=prompt, config=cfg)))


# 연결된 AI (키가 있는 것만, 회차당 각 1번) — 둘 다 있으면 둘 다 제안 → 화면에서 Claude/Gemini 구분
PROVIDERS = [("claude", "ANTHROPIC_API_KEY", ask_claude), ("gemini", "GEMINI_API_KEY", ask_gemini)]


def run(db, dry=False):
    latest = db.get("lotto_winning_numbers", {"select": "round", "order": "round.desc", "limit": "1"})[0]["round"]
    prompt = context(db, latest)
    if dry:
        print(prompt)
        print("\n드라이런 — AI 호출 안 함 · 연결된 AI:", [p for p, env, _ in PROVIDERS if os.environ.get(env)] or "없음")
        return None
    active = [(p, f) for p, env, f in PROVIDERS if os.environ.get(env)]
    if not active:
        print("AI 키 없음 — AI 전략기획부 건너뜀")
        db.insert("strategy_runs", {"kind": "ai_direction", "status": "skipped", "after_round": latest,
                                    "note": "API 키 미등록 — 수동 방향만 검증"})
        return None
    results = {}
    # 하루 1번 (한국시간 기준 오늘 0시 이후에 이미 제안했으면 건너뜀)
    now_kst = datetime.now(timezone.utc) + timedelta(hours=9)
    day_start = (datetime(now_kst.year, now_kst.month, now_kst.day, tzinfo=timezone.utc) - timedelta(hours=9)).isoformat()
    have = {h["code"] for h in db.get("strategy_hypotheses", {"select": "code"})}
    for name, ask in active:
        done = db.get("strategy_directions", {"select": "id", "source": "eq.ai", "created_at": f"gte.{day_start}",
                                              "model": f"ilike.*{name}*", "limit": "1"})
        if done:
            print(f"오늘 {name} 제안 이미 있음 — 건너뜀")
            continue
        try:
            data, model, usage = ask(prompt)
        except AiFailed as e:
            db.insert("strategy_runs", {"kind": "ai_direction", "status": "failed", "after_round": latest,
                                        "stats": {"provider": name}, "note": str(e)})
            print(f"{name}: {e}")
            continue
        saved_d, saved_h, dup = 0, 0, 0
        for d in (data.get("directions") or [])[:MAX_DIRECTIONS]:
            specs = []
            for h in d.get("hypotheses") or []:
                spec = {"condition": h["condition"], "outcome": h["outcome"], "expect": h["expect"]}
                if h.get("condition2") not in (None, "none", h["condition"]):
                    spec["condition2"] = h["condition2"]
                if not F.valid(spec):
                    continue
                code = F.spec_code(spec)
                if code in have:
                    dup += 1
                    continue
                if saved_h + len(specs) >= DAILY_HYPS:
                    break
                have.add(code)
                specs.append((spec["condition"], spec.get("condition2", "none"), spec["outcome"], spec["expect"]))
            if not specs:
                continue
            did = db.insert("strategy_directions", {"after_round": latest, "source": "ai", "model": model,
                                                    "title": d["title"][:200], "rationale": d["rationale"][:2000],
                                                    "focus": d.get("focus") if d.get("focus") in FOCUS else None})
            saved_h += F.add_hypotheses(db, did, specs, latest)
            saved_d += 1
        # 응용 가설: 이전 가설(parent_code)에 조건 보충 · 결과 변경 — 부모 가설의 방향 카드 아래로
        applied_saved = 0
        parent_dir = {h["code"]: h.get("direction_id") for h in db.get("strategy_hypotheses", {"select": "code,direction_id"})}
        for a in (data.get("applied") or []):
            if applied_saved >= DAILY_APPLIED:
                break
            par = a.get("parent_code")
            if par not in parent_dir:
                continue
            spec = {"condition": a["condition"], "outcome": a["outcome"], "expect": a["expect"], "kind": "applied", "parent": par}
            if a.get("condition2") not in (None, "none", a["condition"]):
                spec["condition2"] = a["condition2"]
            if not F.valid(spec) or F.spec_code(spec) in have:
                dup += 1
                continue
            have.add(F.spec_code(spec))
            applied_saved += F.add_specs(db, parent_dir[par], [spec], latest)
        # 판매점 가설 (명당) — 방향 1개로 묶어 저장
        store_saved = 0
        sd_ = data.get("store_direction") or {}
        sspecs = []
        for h in sd_.get("hypotheses") or []:
            spec = {"condition": h["condition"], "outcome": h["outcome"], "expect": h["expect"], "kind": "base", "level": "store"}
            if h.get("condition2") not in (None, "none", h["condition"]):
                spec.update(condition2=h["condition2"], kind="supplement")
            if not F.valid(spec) or F.spec_code(spec) in have:
                dup += 1
                continue
            if len(sspecs) >= DAILY_STORE:
                break
            have.add(F.spec_code(spec))
            sspecs.append(spec)
        if sspecs:
            sdid = db.insert("strategy_directions", {"after_round": latest, "source": "ai", "model": model,
                                                     "title": (sd_.get("title") or "판매점 가설")[:200],
                                                     "rationale": (sd_.get("rationale") or "")[:2000], "focus": "stores"})
            store_saved = F.add_specs(db, sdid, sspecs, latest)
            saved_d += 1
        stats = dict(usage, provider=name, model=model, version=VERSION, directions=saved_d, hypotheses=saved_h,
                     applied=applied_saved, store=store_saved, duplicates_skipped=dup)
        db.insert("strategy_runs", {"kind": "ai_direction", "status": "success", "after_round": latest, "stats": stats})
        print(f"{latest}회 {name}({model}) 방향 {saved_d}개 · 새 가설 {saved_h}개 · 응용 {applied_saved}개 · 판매점 {store_saved}개 · 중복 제외 {dup} · 토큰 {usage}")
        results[name] = stats
    return results


# ── 연금복권 가설 (가설 트랙 · 연금 탭) ─────────────────────────────
PENSION_SYSTEM = """당신은 로또 연구팀의 'AI 전략기획부'입니다. 오늘은 연금복권720+ 가설을 냅니다.
연금복권720+: 매주 목요일 추첨, 1등 = 조(1~5) + 6자리 숫자 모두 일치, 2등 = 6자리 일치(조 무관).
당신의 가설은 '가설 트랙'이 검증을 기다리지 않고 바로 씁니다 — 이번 회차 조건이 참이고 최근 최대 200회에서
방향이 맞은 가설만 힘을 받아 다음 회차 번호(조 + 6자리)를 고르고, 실전에서 맞히면 힘이 커집니다.
조건·결과·기대 방향은 주어진 목록의 키에서만 고릅니다. 조건 두 개를 겹치려면 condition2 (아니면 "none").
모든 조건은 추첨 전에 알 수 있는 것(회차·날짜·계절·직전 회차 1등 번호)입니다.
제목·이유(왜 그렇게 상상했는지)를 한국어로 짧게 쓰고, 번호 가설 10개(hypotheses)를 내세요. 이미 있는 조합은 고르지 마세요.
판매점 가설도 5개(store_hypotheses) 내세요 — '어떤 연금 판매점에서 다음 회차 연금 1·2등이 기대(최근 이력)보다 더 나오나'.
판매점 가설은 판매점 조건 목록(ps_)에서 고르고 결과는 ps_next 입니다. 맞으면 연금 명당 순위에 바로 반영됩니다.
연금 용지는 번호가 찍혀 진열돼 있어 '판매점 + 조 + 끝자리'만 골라 삽니다 — p_group · p_last · ps_ 가설이 그 추천에 바로 쓰입니다.
목록에 없는 가설은 buy_ideas 로 직접 창조하세요 (최대 3개, 2026-11-30 사용자 지시 — 가설은 제미나이가 만든다):
  idea = 무엇을 보고 왜 그렇게 상상했는지 한두 문장 · groups = 살 조 1~2개 · last1 = 끝 1자리 · last2 = 끝 2자리 · stores = 판매점(주어진 목록의 이름 그대로, 0~3곳).
  첫 번째 아이디어가 이번 회차 '살 것'의 주력이 됩니다. 아이디어마다 실전 성적이 쌓여 다음 회차 자료로 돌아옵니다.
관점 (2026-11-30 사용자 지시): 수학적 · 과학적 · 우연적 · 행운적 · 확률적 · 패턴적 — 여섯 관점으로 보고, 필요하면 두세 관점을 이어서(예: [확률적+패턴적]) 하나의 추리로 만드세요. 이 여섯 말고도 필요한 관점이 있으면 스스로 끌어와 이름을 붙여 씁니다. 이유 맨 앞에 [관점] 을 붙입니다.
결과는 가설일 뿐이며 한 장의 1등 확률(1/5,000,000)을 바꾸지 않습니다."""


def pension_schema():
    return {"type": "object", "additionalProperties": False, "properties": {
        "title": {"type": "string"}, "rationale": {"type": "string"},
        "store_hypotheses": {"type": "array", "items": {"type": "object", "additionalProperties": False, "properties": {
            "condition": {"type": "string", "enum": list(PN.PENSION_STORE_CONDITIONS)},
            "condition2": {"type": "string", "enum": ["none"] + list(PN.PENSION_STORE_CONDITIONS)},
            "outcome": {"type": "string", "enum": list(PN.PENSION_STORE_OUTCOMES)},
            "expect": {"type": "string", "enum": ["higher", "lower"]}},
            "required": ["condition", "condition2", "outcome", "expect"]}},
        "hypotheses": {"type": "array", "items": {"type": "object", "additionalProperties": False, "properties": {
            "condition": {"type": "string", "enum": list(PN.PENSION_CONDITIONS)},
            "condition2": {"type": "string", "enum": ["none"] + list(PN.PENSION_CONDITIONS)},
            "outcome": {"type": "string", "enum": list(PN.PENSION_OUTCOMES)},
            "expect": {"type": "string", "enum": ["higher", "lower"]}},
            "required": ["condition", "condition2", "outcome", "expect"]}},
        "buy_ideas": _buy_idea_schema()},
        "required": ["title", "rationale", "hypotheses", "store_hypotheses", "buy_ideas"]}


def _buy_idea_schema():
    return {"type": "array", "maxItems": 3, "items": {"type": "object", "additionalProperties": False, "properties": {
        "lens": {"type": "string"}, "idea": {"type": "string"},
        "groups": {"type": "array", "minItems": 1, "maxItems": 2, "items": {"type": "integer", "minimum": 1, "maximum": 5}},
        "last1": {"type": "integer", "minimum": 0, "maximum": 9},
        "last2": {"type": "string"},
        "stores": {"type": "array", "maxItems": 3, "items": {"type": "string"}}},
        "required": ["lens", "idea", "groups", "last1", "last2", "stores"]}}


def clean_ideas(raw, store_names):
    """제미나이가 창조한 구매 아이디어 정리 (순수 함수) — 틀린 값은 버리고, 끝 2자리의 끝은 끝 1자리와 맞춘다"""
    out = []
    for x in (raw or [])[:3]:
        gs = sorted({int(g) for g in x.get("groups") or [] if isinstance(g, int) and 1 <= g <= 5})[:2]
        l1 = x.get("last1")
        l2 = "".join(ch for ch in str(x.get("last2") or "") if ch.isdigit())[-2:]
        if not gs or not isinstance(l1, int) or not 0 <= l1 <= 9:
            continue
        if len(l2) != 2 or int(l2[-1]) != l1:
            l2 = (l2[:1] or "0") + str(l1)
        out.append({"lens": str(x.get("lens") or "")[:40], "idea": str(x.get("idea") or "")[:400], "groups": gs, "last1": l1,
                    "last2": [l2], "stores": [s for s in (x.get("stores") or []) if s in store_names][:3]})
    return out


def pension_recent(db):
    """창조용 자료 — 최근 30회 1등 (조 · 번호) · 이번 연금 명당 목록 (판매점 이름은 여기서만 고른다)"""
    out = []
    try:
        rows = db.get("pension_winning_numbers", {"select": "round,winning_group,winning_number", "order": "round.desc", "limit": "30"})
        out.append("\n# 최근 30회 연금 1등 (회차: 조-번호)")
        out.append(" · ".join(f"{r['round']}: {r['winning_group']}-{r['winning_number']}" for r in rows))
        st = db.get("research_results", {"select": "payload->stores->stores", "research_type": "eq.pension_briefing",
                                         "order": "target_round.desc", "limit": "1"})
        names = [s.get("name") for s in ((st[0].get("stores") if st else None) or []) if s.get("name")]
        if names:
            out.append("# 연금 명당 목록 (buy_ideas.stores 는 이 이름 그대로): " + ", ".join(names))
    except Exception as e:  # 자료가 없어도 가설은 낸다
        out.append(f"# 최근 자료 못 읽음: {str(e)[:80]}")
    return out


def buy_feedback(db):
    """연금 구매 가이드(조 · 끝자리 · 판매점)의 실전 성적 · 되짚기 → 제미나이가 보고 다음 가설(p_group · p_last · ps_)을 고친다"""
    try:
        r = db.get("research_results", {"select": "payload->buy", "research_type": "eq.pension_briefing",
                                        "order": "target_round.desc", "limit": "1"})
        bu = (r[0].get("buy") if r else None) or {}
    except Exception:
        return []
    if not bu:
        return []
    ch, rec, bt = bu.get("chance") or {}, bu.get("record") or {}, bu.get("backtest") or {}
    name = {"group": "조 2개", "last1": "끝 1자리", "last2": "끝 2자리 후보 2개", "stores": "판매점 5곳"}
    kor = {"group": "조", "last1": "끝1", "last2": "끝2"}
    idea_lines = [f"- 지난 회차 당신의 아이디어 [{i.get('lens')}] {str(i.get('idea'))[:80]} → "
                  + " · ".join(f"{kor.get(k, k)} {'맞음' if v else '틀림'}" for k, v in (i.get("hits") or {}).items())
                  for i in bu.get("ideas_scored") or []]
    for k, label in (("record_ai", "당신의 아이디어 누적"), ("record_rule", "빈도 규칙 누적")):
        for kk, v in (bu.get(k) or {}).items():
            idea_lines.append(f"- {label} {name.get(kk, kk)}: {v[1]}/{v[0]}" + (f" (우연 {ch[kk] * v[0]:.1f})" if kk in ch else ""))
    out = ["\n# 구매 가이드 성적 — 용지는 번호가 찍혀 진열돼 있어 '판매점 + 조 + 끝자리'만 골라 삽니다.",
           "# 조 · 끝자리는 빈도 + 당신의 p_group · p_last 가설 방향으로, 판매점은 연금 명당 순위(+ ps_ 가설)로 고릅니다.",
           "# 우연보다 못하면 그 방향의 가설을 바꾸세요 (p_group · p_last · ps_ 가설이 직접 반영됩니다)."]
    for k, v in rec.items():
        n, h = v
        c = ch.get(k)
        out.append(f"- 실전 {name.get(k, k)}: {h}/{n}회 맞음" + (f" (우연 기대 {c * n:.1f})" if c is not None else ""))
    if bt.get("rounds"):
        out.append(f"- 빈도 규칙만 되짚기 {bt['rounds']}회: " + " · ".join(
            f"{name[k]} {bt.get(k, 0)} (우연 {ch.get(k, 0) * bt['rounds']:.1f})" for k in ("group", "last1", "last2")))
    out += idea_lines
    if bu.get("groups"):
        out.append(f"- 이번 추천: 조 {bu['groups']} · 끝 {bu.get('last1')} · 끝 2자리 {bu.get('last2')}")
    return out


def pension_context(db, have_codes, n_numbers):
    lines = ["# 연금 가설 어휘", "조건:"] + [f"- {k}: {v}" for k, v in PN.PENSION_CONDITIONS.items()]
    lines += ["결과:"] + [f"- {k}: {v}" for k, v in PN.PENSION_OUTCOMES.items()]
    lines += ["판매점 조건:"] + [f"- {k}: {v}" for k, v in PN.PENSION_STORE_CONDITIONS.items()]
    lines += ["판매점 결과:"] + [f"- {k}: {v}" for k, v in PN.PENSION_STORE_OUTCOMES.items()]
    lines += buy_feedback(db)
    lines += pension_recent(db)
    lines += [f"\n# 저장된 연금 당첨번호: {n_numbers}회 (관리자 입력 중 · 50회부터 가설 트랙 가동)",
              "# 이미 있는 연금 가설 (다시 내지 마세요):"] + [f"- {c}" for c in sorted(have_codes)][:200]
    return "\n".join(lines)


def run_pension(db, dry=False):
    latest = db.get("lotto_winning_numbers", {"select": "round", "order": "round.desc", "limit": "1"})[0]["round"]
    have = {h["code"] for h in db.get("strategy_hypotheses", {"select": "code"}) if str(h["code"]).startswith("pension")}
    n_numbers = len(db.get("pension_winning_numbers", {"select": "round"}))
    prompt = pension_context(db, have, n_numbers)
    if dry:
        print(prompt)
        return None
    now_kst = datetime.now(timezone.utc) + timedelta(hours=9)
    day_start = (datetime(now_kst.year, now_kst.month, now_kst.day, tzinfo=timezone.utc) - timedelta(hours=9)).isoformat()
    out = {}
    for name, env, ask in PROVIDERS:
        if not os.environ.get(env):
            continue
        done = db.get("strategy_directions", {"select": "id", "source": "eq.ai", "focus": "eq.pension",
                                              "created_at": f"gte.{day_start}", "model": f"ilike.*{name}*", "limit": "1"})
        if done:
            print(f"오늘 {name} 연금 제안 이미 있음 — 건너뜀")
            continue
        try:
            data, model, usage = ask(prompt, system=PENSION_SYSTEM, sch=pension_schema())
        except AiFailed as e:
            db.insert("strategy_runs", {"kind": "ai_pension", "status": "failed", "after_round": latest,
                                        "stats": {"provider": name}, "note": str(e)})
            print(f"{name} 연금: {e}")
            continue
        specs, dup = [], 0
        for h in data.get("hypotheses") or []:
            spec = {"condition": h["condition"], "outcome": h["outcome"], "expect": h["expect"], "kind": "base", "level": "pension"}
            if h.get("condition2") not in (None, "none", h["condition"]):
                spec["condition2"] = h["condition2"]
            if spec["condition"] not in PN.PENSION_CONDITIONS or spec["outcome"] not in PN.PENSION_OUTCOMES \
                    or spec.get("condition2", spec["condition"]) not in PN.PENSION_CONDITIONS:
                continue
            code = PN.pension_code(spec)
            if code in have:
                dup += 1
                continue
            if len(specs) >= DAILY_PENSION:
                break
            have.add(code)
            specs.append(spec)
        sspecs = []
        for h in data.get("store_hypotheses") or []:
            spec = {"condition": h["condition"], "outcome": h["outcome"], "expect": h["expect"], "kind": "base", "level": "pension_store"}
            if h.get("condition2") not in (None, "none", h["condition"]):
                spec["condition2"] = h["condition2"]
            if spec["condition"] not in PN.PENSION_STORE_CONDITIONS or spec.get("condition2", spec["condition"]) not in PN.PENSION_STORE_CONDITIONS \
                    or spec["outcome"] not in PN.PENSION_STORE_OUTCOMES:
                continue
            code = PN.pension_store_code(spec)
            if code in have or len(sspecs) >= DAILY_PENSION_STORE:
                dup += code in have
                continue
            have.add(code)
            sspecs.append(spec)
        saved = 0
        if specs or sspecs:
            did = db.insert("strategy_directions", {"after_round": latest, "source": "ai", "model": model,
                                                    "title": (data.get("title") or "연금복권 가설")[:200],
                                                    "rationale": (data.get("rationale") or "")[:2000], "focus": "pension"})
            rows = [{"direction_id": did, "code": PN.pension_code(sp), "statement": PN.pension_statement(sp), "spec": sp,
                     "status": "proposed", "created_round": latest} for sp in specs]
            rows += [{"direction_id": did, "code": PN.pension_store_code(sp), "statement": PN.pension_store_statement(sp), "spec": sp,
                      "status": "proposed", "created_round": latest} for sp in sspecs]
            db.upsert("strategy_hypotheses", rows, "code", ignore=True)
            saved = len(rows)
        try:
            sn = {s.get("name") for s in (db.get("research_results", {"select": "payload->stores->stores", "research_type": "eq.pension_briefing",
                                                                      "order": "target_round.desc", "limit": "1"})[0].get("stores") or [])}
        except Exception:
            sn = set()
        ideas = clean_ideas(data.get("buy_ideas"), sn)
        p_target = PN.latest_drawn(datetime.now(timezone.utc).astimezone(PN.KST)) + 1
        stats = dict(usage, provider=name, model=model, version=VERSION, pension=len(specs), pension_store=len(sspecs),
                     duplicates_skipped=dup, buy_ideas=ideas, buy_target=p_target)
        db.insert("strategy_runs", {"kind": "ai_pension", "status": "success", "after_round": latest, "stats": stats})
        print(f"{name}({model}) 연금 가설 번호 {len(specs)} · 판매점 {len(sspecs)} · 중복 제외 {dup} · 토큰 {usage}")
        out[name] = stats
    return out


# ── 스피또 가설 (판매 현황이 쌓이면 검정 · 스피또 탭) ─────────────────────
SPEETTO_SYSTEM = """당신은 로또 연구팀의 'AI 전략기획부'입니다. 오늘은 스피또(즉석복권 500 · 1000 · 2000) 가설을 냅니다.
스피또는 게임마다 여러 차수가 동시에 팔리고, 동행복권이 차수별 출고율과 남은 1·2등 매수를 공개합니다.
비서가 이 판매 현황을 매일 모읍니다. 당신의 가설은 '어떤 차수에서 다음 7일 동안 1등이 더 많이/적게 나가나' 같은 것으로,
판매 현황이 쌓이는 대로 검정되고, 맞으면 '어느 게임·차수를 사면 좋은가' 추천에 쓰입니다.
조건·결과·기대 방향은 주어진 목록의 키에서만 고릅니다. 조건 두 개를 겹치려면 condition2 (아니면 "none").
제목·이유를 한국어로 짧게 쓰고 가설 8개를 내세요. 이미 있는 조합은 고르지 마세요.
결과는 가설일 뿐이며 한 장의 당첨 확률을 바꾸지 않습니다."""


def speetto_schema():
    return {"type": "object", "additionalProperties": False, "properties": {
        "title": {"type": "string"}, "rationale": {"type": "string"},
        "hypotheses": {"type": "array", "items": {"type": "object", "additionalProperties": False, "properties": {
            "condition": {"type": "string", "enum": list(SP.SPEETTO_CONDITIONS)},
            "condition2": {"type": "string", "enum": ["none"] + list(SP.SPEETTO_CONDITIONS)},
            "outcome": {"type": "string", "enum": list(SP.SPEETTO_OUTCOMES)},
            "expect": {"type": "string", "enum": ["higher", "lower"]}},
            "required": ["condition", "condition2", "outcome", "expect"]}}},
        "required": ["title", "rationale", "hypotheses"]}


def run_speetto(db, dry=False):
    latest = db.get("lotto_winning_numbers", {"select": "round", "order": "round.desc", "limit": "1"})[0]["round"]
    have = {h["code"] for h in db.get("strategy_hypotheses", {"select": "code"}) if str(h["code"]).startswith("speetto:")}
    lines = ["# 스피또 가설 어휘", "조건:"] + [f"- {k}: {v}" for k, v in SP.SPEETTO_CONDITIONS.items()]
    lines += ["결과:"] + [f"- {k}: {v}" for k, v in SP.SPEETTO_OUTCOMES.items()]
    lines += ["# 이미 있는 스피또 가설 (다시 내지 마세요):"] + [f"- {c}" for c in sorted(have)][:200]
    prompt = "\n".join(lines)
    if dry:
        print(prompt)
        return None
    now_kst = datetime.now(timezone.utc) + timedelta(hours=9)
    day_start = (datetime(now_kst.year, now_kst.month, now_kst.day, tzinfo=timezone.utc) - timedelta(hours=9)).isoformat()
    out = {}
    for name, env, ask in PROVIDERS:
        if not os.environ.get(env):
            continue
        done = db.get("strategy_directions", {"select": "id", "source": "eq.ai", "focus": "eq.speetto",
                                              "created_at": f"gte.{day_start}", "model": f"ilike.*{name}*", "limit": "1"})
        if done:
            print(f"오늘 {name} 스피또 제안 이미 있음 — 건너뜀")
            continue
        try:
            data, model, usage = ask(prompt, system=SPEETTO_SYSTEM, sch=speetto_schema())
        except AiFailed as e:
            db.insert("strategy_runs", {"kind": "ai_speetto", "status": "failed", "after_round": latest,
                                        "stats": {"provider": name}, "note": str(e)})
            print(f"{name} 스피또: {e}")
            continue
        specs, dup = [], 0
        for h in data.get("hypotheses") or []:
            spec = {"condition": h["condition"], "outcome": h["outcome"], "expect": h["expect"], "kind": "base", "level": "speetto"}
            if h.get("condition2") not in (None, "none", h["condition"]):
                spec["condition2"] = h["condition2"]
            if spec["condition"] not in SP.SPEETTO_CONDITIONS or spec.get("condition2", spec["condition"]) not in SP.SPEETTO_CONDITIONS \
                    or spec["outcome"] not in SP.SPEETTO_OUTCOMES:
                continue
            code = SP.speetto_code(spec)
            if code in have or len(specs) >= DAILY_SPEETTO:
                dup += code in have
                continue
            have.add(code)
            specs.append(spec)
        if specs:
            did = db.insert("strategy_directions", {"after_round": latest, "source": "ai", "model": model,
                                                    "title": (data.get("title") or "스피또 가설")[:200],
                                                    "rationale": (data.get("rationale") or "")[:2000], "focus": "speetto"})
            db.upsert("strategy_hypotheses", [{"direction_id": did, "code": SP.speetto_code(sp), "statement": SP.speetto_statement(sp),
                                               "spec": sp, "status": "proposed", "created_round": latest} for sp in specs],
                      "code", ignore=True)
        stats = dict(usage, provider=name, model=model, version=VERSION, speetto=len(specs), duplicates_skipped=dup)
        db.insert("strategy_runs", {"kind": "ai_speetto", "status": "success", "after_round": latest, "stats": stats})
        print(f"{name}({model}) 스피또 가설 {len(specs)}개 · 중복 제외 {dup} · 토큰 {usage}")
        out[name] = stats
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--dry-run", action="store_true")
    ap.add_argument("--parts", default="direction,pension,speetto",
                    help="오늘 돌릴 몫 (research_ai_week.py — 요일 나눠 돌리기). 빈 값이면 아무것도 안 함")
    a = ap.parse_args()
    parts = {x for x in a.parts.split(",") if x}
    url, key = os.environ.get("SUPABASE_URL", ""), os.environ.get("SUPABASE_KEY", "")
    if not url or not key:
        sys.exit("SUPABASE_URL / SUPABASE_KEY 환경변수 필요")
    if not a.dry_run and os.environ.get("GITHUB_ACTIONS") != "true":
        sys.exit("저장은 서버(GitHub Actions)에서만 합니다. 로컬은 --dry-run 만 허용")
    db = R.Db(url, key, dry=a.dry_run)
    if "direction" in parts:
        run(db, a.dry_run)
    try:
        if "pension" in parts:
            run_pension(db, a.dry_run)
    except Exception as e:   # 연금 가설 실패가 로또 쪽을 막지 않는다
        print(f"연금 가설 실패: {type(e).__name__} {str(e)[:200]}")
    try:
        if "speetto" in parts:
            run_speetto(db, a.dry_run)
    except Exception as e:
        print(f"스피또 가설 실패: {type(e).__name__} {str(e)[:200]}")


if __name__ == "__main__":
    main()
