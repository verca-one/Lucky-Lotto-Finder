import 'package:flutter_app/services/research/briefing_hit_check.dart';
import 'package:flutter_app/widgets/briefing_buy_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

HitGroup g(String key, int n) => HitGroup(kHitGroups.firstWhere((d) => d.key == key), sets: [
      for (var i = 0; i < n; i++) HitSet([for (var k = 1; k <= 6; k++) i * 6 + k]),
    ]);

void main() {
  // 2026-12-20 사용자 지시 — 회차 채점과 같은 구성: 공식 · 비인기 · 구매예측 · 제미나이 각 5세트 = 20세트
  test('묶음마다 5세트 — 서버 몫과 무관 · 아직 등록 안 된 묶음은 빠짐 · 삼안엔진 · 반대로는 안 보임', () {
    expect(buyCounts(null), {'official': 5, 'popularity': 5, 'purchase': 5, 'hypothesis': 5});
    expect(buyCounts({'popularity': 4, 'hypothesis': 1}), buyCounts(null));
    final all = HitRound(round: 1260, groups: [g('official', 5), g('popularity', 5), g('purchase', 5), g('hypothesis', 5), g('council_muse', 5), g('reverse', 3)]);
    final p = buyPicks([all], 1260, null);
    expect(p.length, 20);
    expect(p.first.$2, '공식 최종 추천번호 1');
    expect(p.last.$1, '1260:hypothesis:4');
    final mon = HitRound(round: 1260, groups: [g('official', 5), g('purchase', 5)]); // 월요일 — 비인기 · 제미나이 전
    expect(buyPicks([mon], 1260, null).length, 10);
    expect(buyWon(20), '20,000원');
  });

  testWidgets('화면 — 이번 주 추천번호 20,000원 · 묶음마다 5세트 · 제미나이 앞 2세트 일반제공', (t) async {
    SharedPreferences.setMockInitialValues({});
    t.view.physicalSize = const Size(1080, 12000);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final r = HitRound(round: 1255, groups: [g('official', 5), g('popularity', 5), g('purchase', 5), g('hypothesis', 5), g('council_muse', 5), g('reverse', 5)]);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: BriefingBuyCard(target: 1255, rounds: [r])))));
    await t.pumpAndSettle();
    expect(find.text('이번 주 추천번호 20,000원 (20세트)'), findsOneWidget);
    for (final x in ['공식 최종 추천번호 · 5세트 · 5,000원', '비인기 추천조합 · 5세트 · 5,000원', '구매예측 번호 · 5세트 · 5,000원', '제미나이 추천번호 · 5세트 · 5,000원']) {
      expect(find.text(x), findsOneWidget, reason: x);
    }
    expect(find.textContaining('뮤즈'), findsNothing);
    expect(find.textContaining('반대로'), findsNothing);
    expect(find.text('일반제공'), findsNWidgets(2));
  });
}
