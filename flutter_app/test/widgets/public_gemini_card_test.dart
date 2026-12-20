import 'package:flutter/material.dart';
import 'package:flutter_app/widgets/public_gemini_card.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('복권재미 제미나이 추천번호 — 2세트 · 회차 표시 / 없으면 화요일 안내', (t) async {
    await t.pumpWidget(MaterialApp(home: Scaffold(body: PublicGeminiCard(loader: () async => (1256, [[1, 2, 3, 4, 5, 6], [7, 8, 9, 10, 11, 12]])))));
    await t.pumpAndSettle();
    expect(find.text('복권명당 추천번호 — 1256회'), findsOneWidget);
    expect(find.byKey(const ValueKey('no_guarantee')), findsOneWidget);
    expect(find.text('추천'), findsOneWidget); // 진행표 — 화요일
    expect(find.text('12'), findsOneWidget);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: PublicGeminiCard(key: const ValueKey('x'), loader: () async => null))));
    await t.pumpAndSettle();
    expect(find.text('이번 주 번호는 화요일 저녁에 나옵니다.'), findsOneWidget);
  });
}
