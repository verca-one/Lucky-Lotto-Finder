# 합작 1안 (Claude 정리) — 뮤즈의 '보너스 역전' 점수 + GPT의 '공백 기간 재등장' 점수를 같은 무게로 더한다.
#   두 점수를 45개 번호 안에서 표준화해 더하고, 세트 구성은 뮤즈 방식(상위 3개 고정수 + 다음 15개를 3개씩).
#   무게 · 구성은 채점 전에 정했다 (1 : 1, 고정수 3개) — 채점표를 보고 고르지 않음.
import importlib.util
import os

_here = os.path.dirname(os.path.abspath(__file__))


def _z(vals):
    xs = vals[1:]
    mu = sum(xs) / 45
    sd = (sum((v - mu) ** 2 for v in xs) / 45) ** 0.5
    return [0.0] + [(v - mu) / sd if sd else 0.0 for v in xs]


def _muse(history):
    main, bc, pp = [0] * 46, [0] * 46, [0] * 46
    pb = history[-1][1]
    for nums, b in history:
        bc[b] += 1
        for x in nums:
            main[x] += 1
            if pb in nums and x != pb:
                pp[x] += 1
    rec = history[-3:]
    ld = sum(sum(1 for x in n if x <= 22) for n, _ in rec) / len(rec) - 44 / 15
    lr = [0.0] + [(-ld if x <= 22 else ld) for x in range(1, 46)]
    zb, zm, zp, zl = _z(bc), _z(main), _z(pp), _z(lr)
    return [0.0] + [zb[x] - 0.3 * zm[x] - 0.4 * zp[x] + 0.3 * zl[x] for x in range(1, 46)]


def _gap(history, cap=20):
    last, hits, totals = {}, [0] * (cap + 1), [0] * (cap + 1)
    for t, (nums, _) in enumerate(history):
        for n, prev in last.items():
            totals[min(t - prev - 1, cap)] += 1
        for n in nums:
            if n in last:
                hits[min(t - last[n] - 1, cap)] += 1
            last[n] = t
    out = [0.0] * 46
    for n in range(1, 46):
        g = min(len(history) - last[n] - 1, cap) if n in last else None
        out[n] = 6 / 45 if g is None else (hits[g] + 12) / (totals[g] + 90)
    return out


def predict(history):
    a, b = _z(_muse(history)), _z(_gap(history))
    order = sorted(range(1, 46), key=lambda x: (-(a[x] + b[x]), x))
    core, rest = order[:3], order[3:18]
    return [sorted(core + rest[i * 3:(i + 1) * 3]) for i in range(5)]
