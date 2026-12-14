# GPT 1안 (2026-12-15 전달) — 생존분석: 미출현 기간별 조건부 재등장 확률
# 관점: 생존분석을 활용한 미출현 기간별 조건부 재등장 확률
# 근거: 전체 과거 회차에서 동일한 공백 기간 이후의 실제 출현 비율을 학습한다.
# 표본 부족은 이론 확률로 보정하고 상위 30개 번호를 5세트에 분산한다.
def predict(history):
    cap = 20
    last = {}
    hits = [0] * (cap + 1)
    totals = [0] * (cap + 1)

    for t, (nums, _) in enumerate(history):
        for n, prev in last.items():
            gap = min(t - prev - 1, cap)
            totals[gap] += 1

        for n in nums:
            if n in last:
                gap = min(t - last[n] - 1, cap)
                hits[gap] += 1
            last[n] = t

    def score(n):
        if n not in last:
            return 6 / 45

        gap = min(len(history) - last[n] - 1, cap)
        return (hits[gap] + 12) / (totals[gap] + 90)

    order = sorted(
        range(1, 46),
        key=score,
        reverse=True
    )

    return [
        sorted(order[i:30:5])
        for i in range(5)
    ]
