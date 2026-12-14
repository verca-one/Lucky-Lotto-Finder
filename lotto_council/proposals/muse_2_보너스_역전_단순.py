# 뮤즈 2안 (2026-12-15 전달) — 1안에서 저·고 균형 재료만 뺌 (계수 0.3 · 0.4, 고정수 3개는 그대로)
# 관점: '7번째 공(보너스)의 역전' — 보너스로 자주 뽑혔으나 본번호로는 덜 뽑힌 번호가 다음 본번호로 넘어온다고 본다.
# 직전 보너스와의 역대 동반 출현이 많은 번호는 상극으로 할인한다. 저·고 균형 재료는 단독 검증이 약해 2차 안에서는 뺐다.
# 세트 구성: 상위 3개를 전 세트 고정수로 공유하고 다음 15개를 순위순 3개씩 묶어, 맞을 때 3개 이상으로 몰리게 한다.
def predict(history):
    main = [0] * 46
    bonus_cnt = [0] * 46
    pair_prev_bonus = [0] * 46
    prev_bonus = history[-1][1] if history else 0
    for nums, bonus in history:
        bonus_cnt[bonus] += 1
        for x in nums:
            main[x] += 1
            if prev_bonus in nums and x != prev_bonus:
                pair_prev_bonus[x] += 1

    def z(vals):
        xs = vals[1:]
        mu = sum(xs) / 45
        sd = (sum((v - mu) ** 2 for v in xs) / 45) ** 0.5
        return [0.0] + [(v - mu) / sd if sd else 0.0 for v in xs]

    zb, zm, zp = z(bonus_cnt), z(main), z(pair_prev_bonus)
    score = [0.0] * 46
    for x in range(1, 46):
        score[x] = zb[x] - 0.3 * zm[x] - 0.4 * zp[x]
    order = sorted(range(1, 46), key=lambda x: (-score[x], x))
    core, rest = order[:3], order[3:18]
    return [sorted(core + rest[i * 3:(i + 1) * 3]) for i in range(5)]
