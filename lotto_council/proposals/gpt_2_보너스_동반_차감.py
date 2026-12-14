# GPT 2안 (2026-12-15 전달)
# 관점: 보너스 출현 빈도와 직전 보너스의 본번호 동반출현을 차감한다.
# 근거: 뮤즈 1안의 핵심 두 변수만 남겨 추가 가중치와 표준화를 제거한다.
# 점수 상위 3개를 공유하고 다음 15개를 3개씩 분산한다.
def predict(history):
    p = history[-1][1]
    score = [0] * 46

    for nums, bonus in history:
        score[bonus] += 1

        if p in nums:
            for n in nums:
                if n != p:
                    score[n] -= 1

    order = sorted(
        range(1, 46),
        key=lambda n: (-score[n], n)
    )

    return [
        sorted(order[:3] + order[i:i+3])
        for i in range(3, 18, 3)
    ]
