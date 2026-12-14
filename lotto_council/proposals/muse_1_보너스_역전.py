# 뮤즈 1안 (2026-12-15 전달)
# 관점: '7번째 공(보너스)의 역전' — 보너스로 자주 뽑혔으나 본번호로는 덜 뽑힌 번호가 다음 본번호로 넘어온다고 본다.
# 직전 보너스와의 역대 동반 출현이 많은 번호는 상극으로 할인하고, 최근 3회의 저번호(≤22) 쏠림 반대쪽에 균형 회복 가점을 준다.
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
    recent = history[-3:]
    low_dev = (sum(sum(1 for x in nums if x <= 22) for nums, _ in recent) / max(len(recent), 1)
               - 44 / 15) if recent else 0.0
    low_raw = [0.0] * 46
    for x in range(1, 46):
        low_raw[x] = -low_dev if x <= 22 else low_dev

    def z(vals):
        xs = vals[1:]
        mu = sum(xs) / 45
        sd = (sum((v - mu) ** 2 for v in xs) / 45) ** 0.5
        return [0.0] + [(v - mu) / sd if sd else 0.0 for v in xs]

    zb, zm, zp, zl = z(bonus_cnt), z(main), z(pair_prev_bonus), z(low_raw)
    score = [0.0] * 46
    for x in range(1, 46):
        score[x] = zb[x] - 0.3 * zm[x] - 0.4 * zp[x] + 0.3 * zl[x]
    order = sorted(range(1, 46), key=lambda x: (-score[x], x))
    core, rest = order[:3], order[3:18]
    return [sorted(core + rest[i * 3:(i + 1) * 3]) for i in range(5)]
