# 제미나이 2안 (2026-12-15 전달)
# 관점: 보너스 번호 없이 10단위 구간 분산(5개 구간)과 직전 4회 미출현 회귀를 결합한 단순 구조 규칙
# 근거: 6개 번호가 한 구간에 몰리기보다 여러 구간에 퍼지는 경향과 단기 재등장 회귀를 최소 계수로 반영
# 과적합을 피하기 위해 최근 4회 휴지기 여부와 5개 구간 분산만 사용하고 세트마다 시작점을 회전
import random


def predict(history):
    rng = random.Random(len(history))
    draws = [h[0] for h in history]
    if not draws:
        return [sorted(rng.sample(range(1, 46), 6)) for _ in range(5)]

    recent4 = set(x for d in draws[-4:] for x in d)
    shift = len(history) % 45
    base_order = list(range(1, 46))
    base_order = base_order[shift:] + base_order[:shift]
    pool = sorted(base_order, key=lambda x: (1 if x in recent4 else 0, rng.random()))

    def band(x):
        return 4 if x >= 40 else (x - 1) // 10

    sets = []
    for s_i in range(5):
        start = (s_i * 6) % len(pool)
        rotated = pool[start:] + pool[:start]
        chosen = []
        used_bands = set()
        for x in rotated:
            b = band(x)
            if b not in used_bands:
                chosen.append(x)
                used_bands.add(b)
                if len(chosen) == 6:
                    break
        for x in rotated:
            if len(chosen) == 6:
                break
            if x not in chosen:
                chosen.append(x)
        sets.append(sorted(chosen))
    return sets
