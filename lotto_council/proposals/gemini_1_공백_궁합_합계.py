# 제미나이 1안 (2026-12-15 전달)
# 관점: 미출현 기간별 재등장 확률(생존/회귀)과 동반출현 응집 + 당첨 합계 균형 결합
# 근거: 상위 풀을 22개로 좁혀 공출현 시너지와 합계(약 138)를 반영해 구성하면 세트 내 중복 적중(3개 이상) 확률을 높일 수 있음
# 한 세트에 고점수·동반출현 번호를 몰아 배치해 30개 분산형보다 3등 이상 몰아 맞히기 약점을 보완
import random
from collections import Counter


def predict(history):
    rng = random.Random(len(history))
    draws = [h[0] for h in history]
    n_d = len(draws)
    if n_d == 0:
        return [sorted(rng.sample(range(1, 46), 6)) for _ in range(5)]

    gap_hits = Counter()
    gap_trials = Counter()
    seen_so_far = set()
    last_idx = {}

    for i, d in enumerate(draws):
        d_set = set(d)
        for x in range(1, 46):
            if x in seen_so_far:
                g = i - last_idx[x]
                gap_trials[g] += 1
                if x in d_set:
                    gap_hits[g] += 1
        for x in d:
            last_idx[x] = i
            seen_so_far.add(x)

    prior = 6.0 / 45.0
    base_prob = {}
    for x in range(1, 46):
        g = (n_d - 1 - last_idx[x]) if x in last_idx else n_d
        h_sum = gap_hits[g] + 0.5 * (gap_hits[g - 1] + gap_hits[g + 1])
        t_sum = gap_trials[g] + 0.5 * (gap_trials[g - 1] + gap_trials[g + 1])
        base_prob[x] = (h_sum + 15.0 * prior) / (t_sum + 15.0)

    co_score = [[0.0] * 46 for _ in range(46)]
    start_i = max(0, n_d - 400)
    denom = max(1, n_d - start_i)
    for i in range(start_i, n_d):
        w = 0.5 + 0.5 * ((i - start_i + 1) / denom)
        d = draws[i]
        for a_i in range(6):
            a = d[a_i]
            for b_i in range(a_i + 1, 6):
                b = d[b_i]
                co_score[a][b] += w
                co_score[b][a] += w

    ranked = sorted(range(1, 46), key=lambda x: (-base_prob[x], x))
    pool = ranked[:22]

    sets = []
    used_cnt = Counter()
    for _ in range(5):
        seed_cands = sorted(
            pool,
            key=lambda x: (-base_prob[x] + 0.03 * used_cnt[x] + rng.uniform(-0.015, 0.015)),
        )
        chosen = [seed_cands[0]]
        rem = [x for x in pool if x not in chosen]
        while len(chosen) < 6 and rem:
            best_x = None
            best_s = -1e9
            cur_sum = sum(chosen)
            for x in rem:
                aff = sum(co_score[x][u] for u in chosen) / (25.0 * len(chosen))
                proj_sum = cur_sum + x + (5 - len(chosen)) * 23.0
                sum_pen = abs(proj_sum - 138.0) * 0.0008
                rep_pen = 0.025 * used_cnt[x]
                jitter = rng.uniform(-0.012, 0.012)
                val = base_prob[x] + aff - sum_pen - rep_pen + jitter
                if val > best_s:
                    best_s = val
                    best_x = x
            chosen.append(best_x)
            rem.remove(best_x)
        for u in chosen:
            used_cnt[u] += 1
        sets.append(sorted(chosen))
    return sets
