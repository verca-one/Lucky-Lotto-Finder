# Claude 1안 — '이웃수 · 이월수 흐름': 직전 회차 번호와 그 양옆(±1), 2회 전 번호가 다시 나오는 흐름을 탄다.
#   근거로 본 것: 직전 회차 번호가 다시 나온 개수 평균 0.827개(우연 0.800), 직전과 2개 겹친 회차 16.9%(무작위 15.3%).
#   점수 = 직전 번호 3 · 직전 번호의 ±1 이웃 2 · 2회 전 번호 1. 점수 높은 번호 12개에서 세트마다 3개, 나머지 3개는 그 밖에서 고르게.
import random


def predict(history):
    last, prev2 = set(history[-1][0]), set(history[-2][0])
    score = {n: 0.0 for n in range(1, 46)}
    for n in last:
        score[n] += 3
        for m in (n - 1, n + 1):
            if 1 <= m <= 45:
                score[m] += 2
    for n in prev2:
        score[n] += 1
    r = random.Random(len(history))
    order = sorted(score, key=lambda n: (-score[n], r.random()))
    hot, rest = order[:12], order[12:]
    return [sorted(r.sample(hot, 3) + r.sample(rest, 3)) for _ in range(5)]
