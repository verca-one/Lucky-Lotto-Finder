# -*- coding: utf-8 -*-
"""회의 검증기 — proposals/*.py 의 predict(history) 를 '실제 발표처럼' 전 회차에 맞춰 본다 (저장 · 외부 접속 없음)

제안 형식:  def predict(history) -> 번호 6개짜리 세트 5개
  history = 그 회차 '전'까지의 당첨번호 [(번호 6개 오름차순, 보너스), ...] (1회부터). 미래 회차는 절대 안 들어온다.
검증: START 회차부터 최신까지 매 회차 그 전 회차까지만 주고 5세트를 받아 실제 당첨번호와 비교.
      앞 절반 · 뒤 절반을 따로 보여 준다 (한쪽에서만 잘 맞으면 그 구간에 맞춘 것).
사용: python verify.py            → 결과.md 를 다시 씀
"""
import csv, glob, importlib.util, math, os, sys

HERE = os.path.dirname(os.path.abspath(__file__))
START = 301
UNSEEN = 51      # 제안자들이 보지 않고 그대로 적용하는 구간의 시작 (2차부터)
P = {3: 0.022244, 4: 0.0013646, 5: 0.0000287, 6: 1 / 8145060}   # 한 세트가 정확히 k개 맞을 확률


def load_draws():
    with open(os.path.join(HERE, "draws.csv"), encoding="utf-8") as f:
        return [(int(r["round"]), tuple(int(r[f"n{i}"]) for i in range(1, 7)), int(r["bonus"])) for r in csv.DictReader(f)]


def check_sets(sets):
    assert len(sets) == 5, "세트 5개여야 함"
    out = []
    for s in sets:
        s = sorted(int(v) for v in s)
        assert len(set(s)) == 6 and 1 <= s[0] and s[-1] <= 45, f"1~45 서로 다른 6개여야 함: {s}"
        out.append(s)
    return out


def run(predict, draws, a, b):
    """[a, b) 구간 — 맞은 개수 분포 · 2등 · 당첨된 주"""
    dist, second, weeks = [0] * 7, 0, 0
    for i in range(a, b):
        _, win, bonus = draws[i]
        sets = check_sets(predict([(d[1], d[2]) for d in draws[:i]]))
        hit = False
        for s in sets:
            m = len(set(s) & set(win))
            dist[m] += 1
            second += m == 5 and bonus in s
            hit |= m >= 3
        weeks += hit
    return dist, second, weeks


def line(name, dist, second, weeks, n_rounds):
    n = sum(dist)
    avg = sum(k * v for k, v in enumerate(dist)) / n
    z = (avg - 0.8) / math.sqrt(0.6145 / n)                      # 세트당 맞은 개수가 우연(0.8)에서 얼마나 벗어났나
    e3 = n * (P[3] + P[4] + P[5] + P[6])
    return (f"| {name} | {n_rounds} | {avg:.3f} ({z:+.1f}) | {weeks} | {dist[3]} | {dist[4]} | {dist[5] - second} | {second} | {dist[6]} | "
            f"{dist[3] + dist[4] + dist[5] + dist[6]} / {e3:.0f} |")


def main():
    draws = load_draws()
    i0 = next(i for i, d in enumerate(draws) if d[0] == START)
    mid = (i0 + len(draws)) // 2
    out = [f"# 검증 결과 — {START}~{draws[-1][0]}회 (매 회차 그 전 회차까지만 보고 5세트)", "",
           "세트당 맞은 개수의 우연 기대는 0.800 입니다. 괄호 안은 우연에서 벗어난 정도(±2 를 넘으면 눈여겨볼 만함, ±3 이면 강함).",
           "'5등 이상 / 우연'은 3개 이상 맞은 세트 수와 우연 기대입니다. 앞 · 뒤 절반 모두에서 좋아야 진짜입니다.", "",
           "| 제안 | 회차 | 세트당 맞은 개수 | 당첨된 주 | 5등 | 4등 | 3등 | 2등 | 1등 | 5등 이상 / 우연 |", "|---|---|---|---|---|---|---|---|---|---|"]
    for path in sorted(glob.glob(os.path.join(HERE, "proposals", "*.py"))):
        name = os.path.splitext(os.path.basename(path))[0]
        spec = importlib.util.spec_from_file_location(name, path)
        mod = importlib.util.module_from_spec(spec)
        try:
            spec.loader.exec_module(mod)
            for tag, a, b in (("전체", i0, len(draws)), ("앞 절반", i0, mid), ("뒤 절반", mid, len(draws)), (f"안 본 구간 {UNSEEN}~{START - 1}회", i0 - (START - UNSEEN), i0)):
                out.append(line(f"{name} · {tag}", *run(mod.predict, draws, a, b), b - a))
            nxt = check_sets(mod.predict([(d[1], d[2]) for d in draws]))
            out.append(f"| ↳ {draws[-1][0] + 1}회 번호 | | " + " / ".join(" ".join(map(str, s)) for s in nxt) + " | | | | | | | |")
        except Exception as e:
            out.append(f"| {name} | 오류 | {type(e).__name__}: {e} | | | | | | | |")
        print(name, "done", file=sys.stderr)
    with open(os.path.join(HERE, "결과.md"), "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(out) + "\n")
    print("\n".join(out))


if __name__ == "__main__":
    main()
