# 기준선 — 회차로 고정한 무작위 5세트 (다른 제안은 이것보다 뚜렷이 나아야 함)
import random


def predict(history):
    r = random.Random(len(history))
    return [sorted(r.sample(range(1, 46), 6)) for _ in range(5)]
