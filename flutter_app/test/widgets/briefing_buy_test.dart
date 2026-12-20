import 'package:flutter_app/services/research/briefing_hit_check.dart';
import 'package:flutter_app/widgets/briefing_buy_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
    expect(p.last.$2, '제미나이 추천번호 1');
    expect(buyWon(15), '15,000원');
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

  testWidgets('화면 — 1255회 실제 몫: 합계 금액 · 묶음마다 세트 수와 금액 · 제미나이 추천번호도 같이', (t) async {
    SharedPreferences.setMockInitialValues({});
    t.view.physicalSize = const Size(1080, 9000);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final r = HitRound(round: 1255, groups: [g('popularity', 5), g('council_muse', 5), g('council_gpt', 5), g('council_claude', 5), g('hypothesis', 5), g('reverse', 5)]);
    final alloc = {'popularity': 5, 'hypothesis': 3, 'council': {'council_muse': 1, 'council_gpt': 2, 'council_claude': 1}}; // 1255회 저장본 (반대로 몫 없음 → 3)
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: BriefingBuyCard(target: 1255, rounds: [r], alloc: alloc)))));
    await t.pumpAndSettle();
    expect(find.text('이번 주 추천번호 15,000원 (15세트)'), findsOneWidget);
    for (final x in ['비인기 · 5세트 · 5,000원', '삼안 · 뮤즈 · 1세트 · 1,000원', '삼안 · 지피티 · 2세트 · 2,000원', '삼안 · 클로드 · 1세트 · 1,000원',
        '제미나이 추천번호 · 3세트 · 3,000원', '반대로 · 3세트 · 3,000원']) {
      expect(find.text(x), findsOneWidget, reason: x);
    }
    expect(find.text('일반제공'), findsNWidgets(2)); // 제미나이 3세트 중 앞 2세트만 복권재미로 나감
  });
}
