# Claude 2안 — '끝수 흐름 + 궁합': 최근 10회에 자주 나온 끝수(일의 자리)와, 역대 같이 자주 나온 짝을 묶는다.
#   끝수 점수 = 최근 10회 그 끝수 출현 수. 씨앗 번호(끝수 점수 높은 번호)를 하나 잡고, 그 번호와 역대 가장 자주 같이 나온 번호들로 채운다.
import random
from collections import Counter


def predict(history):
    r = random.Random(len(history))
    ends = Counter(n % 10 for d, _ in history[-10:] for n in d)
    pair = Counter()
    for d, _ in history:
        for i in range(6):
            for j in range(i + 1, 6):
                pair[(d[i], d[j])] += 1
    seeds = sorted(range(1, 46), key=lambda n: (-ends[n % 10], r.random()))[:10]
    sets, used = [], set()
    for s in r.sample(seeds, 5):
        mates = sorted((n for n in range(1, 46) if n != s), key=lambda n: (-pair[(min(s, n), max(s, n))], n in used, r.random()))
        st = sorted([s] + mates[:5])
        used.update(st)
        sets.append(st)
    return sets
