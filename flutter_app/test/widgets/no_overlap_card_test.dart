import 'package:flutter/material.dart';
import 'package:flutter_app/widgets/no_overlap_card.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('⑤ 안겹침 카드 — 저장본 5세트 · 등록 상태 · 저장본 없으면 안내 · 공개 전에는 번호 숨김', (t) async {
    SharedPreferences.setMockInitialValues({});
    final payload = {
      'picks_status': 'registered', 'covered': 30, 'any_win_pct': 11.87,
      'picks': [
        for (var k = 0; k < 5; k++)
          {'set': [for (var n = 1; n <= 6; n++) k * 6 + n], 'popularity_pct': 3.0, 'share_vs_random': 1.14},
      ],
    };
    Widget host(Widget w) => MaterialApp(home: Scaffold(body: SingleChildScrollView(child: w)));
    await t.pumpWidget(host(NoOverlapCard(target: 1254, loader: (_) async => payload)));
    await t.pumpAndSettle();
    expect(find.text('1254회 안겹침 추천번호'), findsOneWidget);
    expect(find.text('사전 등록 완료'), findsOneWidget);
    expect(find.textContaining('번호 30개를 덮음'), findsOneWidget);
    expect(find.text('30'), findsOneWidget); // 마지막 세트의 마지막 번호공

    await t.pumpWidget(host(NoOverlapCard(key: const ValueKey('b'), target: 1254, loader: (_) async => null)));
    await t.pumpAndSettle();
    expect(find.textContaining('저장본 없음 (당첨자 수'), findsOneWidget);

    await t.pumpWidget(host(NoOverlapCard(key: const ValueKey('c'), target: 1254, released: false, loader: (_) async => payload)));
    await t.pumpAndSettle();
    expect(find.textContaining('월요일 0시 공개 뒤'), findsOneWidget);
    expect(find.text('30'), findsNothing);
  });
}
