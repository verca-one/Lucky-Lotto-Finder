# -*- coding: utf-8 -*-
"""제미나이(조수)가 쓴 predict 함수를 안전하게 돌리는 곳 — 삼안엔진 발전(research_council_evolve.py) · 등록(research_council.py)이 씀

막는 것: ① 코드 검사(허용한 모듈만 import · 밑줄 두 개 이름 · open/exec/eval 등 금지)
        ② 따로 띄운 파이썬(-I, 환경변수 없음 = 비밀키 없음)에서 실행 ③ 시간 제한
자식 과정 사용: python -I sandbox.py child  (stdin: {"code", "mode": "predict"|"backtest", "draws": [[n1..n6, bonus], ...], "spans": [[a, b], ...]})
"""
import ast
import json
import os
import subprocess
import sys

ALLOWED = {"random", "math", "collections", "itertools", "statistics", "functools", "bisect", "heapq"}
BANNED = {"open", "exec", "eval", "compile", "__import__", "input", "globals", "locals", "vars", "getattr", "setattr", "delattr",
          "breakpoint", "exit", "quit", "help", "memoryview", "type", "object", "super"}


def check(code):
    """안전하지 않으면 이유(문자열), 괜찮으면 None"""
    if len(code) > 20000:
        return "코드가 너무 김"
    try:
        tree = ast.parse(code)
    except SyntaxError as e:
        return f"문법 오류: {e}"
    for n in ast.walk(tree):
        if isinstance(n, ast.Import) and any(a.name.split(".")[0] not in ALLOWED for a in n.names):
            return "허용하지 않는 import"
        if isinstance(n, ast.ImportFrom) and (n.module or "").split(".")[0] not in ALLOWED:
            return "허용하지 않는 import"
        if isinstance(n, ast.Name) and (n.id in BANNED or n.id.startswith("__")):
            return f"허용하지 않는 이름 {n.id}"
        if isinstance(n, ast.Attribute) and n.attr.startswith("_"):
            return f"허용하지 않는 속성 {n.attr}"
        if isinstance(n, (ast.Global, ast.Nonlocal, ast.AsyncFunctionDef, ast.ClassDef, ast.With, ast.Try, ast.Raise)):
            return f"허용하지 않는 문장 {type(n).__name__}"
    if not any(isinstance(n, ast.FunctionDef) and n.name == "predict" for n in tree.body):
        return "predict 함수가 없음"
    return None


def _clean(sets):
    out = [sorted(int(v) for v in s) for s in sets]
    assert len(out) == 5 and all(len(set(s)) == 6 and 1 <= s[0] and s[-1] <= 45 for s in out), "5세트 · 1~45 서로 다른 6개여야 함"
    return out


def _child():
    req = json.load(sys.stdin)
    ns = {}
    exec(req["code"], ns)   # 검사를 통과한 코드만, 비밀키 없는 따로 띄운 과정에서
    predict = ns["predict"]
    hist = [(tuple(d[:6]), d[6]) for d in req["draws"]]
    if req["mode"] == "predict":
        json.dump({"sets": _clean(predict(hist))}, sys.stdout)
        return
    out = []
    for a, b in req["spans"]:      # [a, b) — 매 회차 그 전 회차까지만
        hits = ge3 = n = 0
        for i in range(a, b):
            win = set(hist[i][0])
            for s in _clean(predict(hist[:i])):
                m = len(set(s) & win)
                hits += m
                ge3 += m >= 3
                n += 1
        out.append({"avg": hits / n, "ge3": ge3, "sets": n})
    json.dump({"spans": out}, sys.stdout)


def run(code, mode, draws, spans=None, timeout=900):
    """→ 결과 dict. 검사 실패 · 실행 오류 · 시간 초과면 RuntimeError"""
    bad = check(code)
    if bad:
        raise RuntimeError(bad)
    r = subprocess.run([sys.executable, "-I", os.path.abspath(__file__), "child"],
                       input=json.dumps({"code": code, "mode": mode, "draws": draws, "spans": spans or []}),
                       capture_output=True, text=True, timeout=timeout,
                       env={k: os.environ[k] for k in ("SYSTEMROOT", "PATH") if k in os.environ},   # 비밀키는 넘기지 않음 (윈도우는 빈 환경을 못 받음)
                       cwd=os.path.dirname(os.path.abspath(__file__)))
    if r.returncode != 0:
        raise RuntimeError("실행 오류: " + (r.stderr.strip().splitlines() or ["?"])[-1][:200])
    return json.loads(r.stdout)


def selfcheck():
    ok = "import random\ndef predict(history):\n    r = random.Random(len(history))\n    return [sorted(r.sample(range(1, 46), 6)) for _ in range(5)]\n"
    assert check(ok) is None
    for bad in ("import os\ndef predict(h): return []", "def predict(h):\n    return open('x')", "def predict(h):\n    return h.__class__",
                "def predict(h):\n    return __import__('os')", "x = 1", "from os import path\ndef predict(h): return []"):
        assert check(bad), bad
    draws = [[i % 40 + 1, i % 40 + 2, i % 40 + 3, i % 40 + 4, i % 40 + 5, i % 40 + 6, 45] for i in range(30)]
    assert len(run(ok, "predict", draws)["sets"]) == 5
    sp = run(ok, "backtest", draws, [[10, 30]])["spans"][0]
    assert sp["sets"] == 100 and 0 <= sp["avg"] <= 6
    try:
        run("def predict(history):\n    while True:\n        pass\n", "predict", draws, timeout=2)
        raise AssertionError("시간 제한이 안 걸림")
    except subprocess.TimeoutExpired:
        pass
    print("sandbox selfcheck ok")


if __name__ == "__main__":
    _child() if sys.argv[1:] == ["child"] else selfcheck()
