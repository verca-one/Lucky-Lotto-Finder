import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_app/screens/admin_avoid_bought_screen.dart';
import 'package:flutter_app/widgets/budget_pick_card.dart' show BudgetSet;
import 'package:flutter_test/flutter_test.dart';

void main() {
  final bought = [for (var i = 0; i < 5; i++) [for (var v = 1; v <= 6; v++) i * 6 + v]]; // 1~30 을 산 상태

  test('이미 산 번호 피해서 — 안 쓴 번호부터 · 새 세트끼리 안 겹침 · 모자라면 덜 쓰인 번호', () {
    final s = avoidBoughtSets(bought, 3, Random(1));
    expect(s.every((x) => x.toSet().length == 6), true);
    expect([...s[0], ...s[1]].every((v) => v > 30), true); // 처음 두 세트는 31~45 에서만
    expect({...s[0], ...s[1]}.length, 12);
    expect(s[2].where((v) => v > 30).length, 3); // 남은 3개 + 한 번 쓰인 번호 3개
    expect({...s[0], ...s[1], ...s[2]}.containsAll([for (var v = 31; v <= 45; v++) v]), true);
    expect(avoidBoughtSets(const [], 7, Random(2)).expand((x) => x).toSet().length, 42); // 산 게 없으면 고르게 7세트 = 42개
  });

  testWidgets('체크한 세트를 산 번호로 보여 주고 · 금액 넣고 [돌리기] → 5세트', (t) async {
    final b = <BudgetSet>[for (final (i, s) in bought.indexed) ('1255:popularity:$i', '비인기 ${i + 1}', s)];
    await t.pumpWidget(MaterialApp(home: AdminAvoidBoughtScreen(loader: () async => b)));
    await t.pumpAndSettle();
    expect(find.text('이미 산 번호 — 5세트 · 번호 30개'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('avoid_spin'))); // 기본 5,000원
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.byKey(const ValueKey('avoid_result')), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('피해서 뽑은 5세트 · 5000원 — 새로 덮는 번호 15개'), findsOneWidget);
  });
}
