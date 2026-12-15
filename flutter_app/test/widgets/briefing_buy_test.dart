import 'package:flutter_app/services/research/briefing_hit_check.dart';
import 'package:flutter_app/widgets/briefing_buy_card.dart';
import 'package:flutter_test/flutter_test.dart';

HitGroup g(String key, int n) => HitGroup(kHitGroups.firstWhere((d) => d.key == key), sets: [
      for (var i = 0; i < n; i++) HitSet([for (var k = 1; k <= 6; k++) i * 6 + k]),
    ]);

void main() {
  final next = HitRound(round: 1260, groups: [g('popularity', 5), g('council_muse', 2), g('council_gpt', 1), g('council_claude', 1), g('hypothesis', 5)]);

  test('몫이 없으면 기본 15세트 — 비인기 4 · 뮤즈 5 · 지피티 1 · 클로드 1 · 제미나이 1 · 반대로 3', () {
    expect(buyCounts(null), {'popularity': 4, 'council_muse': 5, 'council_gpt': 1, 'council_claude': 1, 'hypothesis': 1, 'reverse': 3});
    final p = buyPicks([next], 1260, null);
    expect(p.length, 9); // 시험 자료의 뮤즈 등록본이 2세트뿐
    expect(p.first.$2, '비인기 1');
    expect(p.last.$1, '1260:hypothesis:0');
  });

  test('서버 몫대로 — 성적 좋은 쪽이 늘어남 · 아직 등록 안 된 묶음은 빠짐', () {
    final alloc = {'popularity': 5, 'hypothesis': 3, 'council': {'council_muse': 2, 'council_gpt': 1, 'council_claude': 1}, 'total': 12};
    expect(buyPicks([next], 1260, alloc).length, 12);
    final wed = HitRound(round: 1260, groups: [...next.groups, g('reverse', 5)]); // 수요일 — 반대로세트 (몫이 없으면 3세트)
    expect(buyPicks([wed], 1260, alloc).length, 15);
    expect(buyPicks([wed], 1260, {...alloc, 'reverse': 5}).last.$1, '1260:reverse:4');
    final early = HitRound(round: 1260, groups: [g('council_muse', 2), g('council_gpt', 1), g('council_claude', 1)]); // 월요일 — 비인기 · 제미나이 전
    expect(buyPicks([early], 1260, alloc).map((e) => e.$2), ['삼안 · 뮤즈 1', '삼안 · 뮤즈 2', '삼안 · 지피티 1', '삼안 · 클로드 1']);
  });
}
