import 'package:flutter/material.dart';
import 'package:flutter_app/widgets/briefing_set_marks.dart' show kBriefingCheckedKey;
import 'package:flutter_app/widgets/budget_pick_card.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final pool = <BudgetSet>[
    ('1255:popularity:0', '비인기 1', [1, 2, 3, 4, 5, 6]),
    ('1255:popularity:1', '비인기 2', [1, 2, 3, 7, 8, 9]),
    ('1255:hypothesis:0', '제미나이 1', [10, 11, 12, 13, 14, 15]),
  ];

  test('금액으로 고르기 — 새 번호를 많이 더하는 세트부터 · 같으면 앞 순서 · 있는 만큼만', () {
    expect(budgetPick(pool, 2).map((p) => p.$2), ['비인기 1', '제미나이 1']); // 비인기 2 는 3개가 겹쳐 뒤로
    expect(budgetPick(pool, 9).length, 3);
    expect(budgetPick(pool, 0), isEmpty);
  });

  testWidgets('금액 입력 → 체크상자 목록 → 하나씩 체크한 것만 산 번호', (t) async {
    SharedPreferences.setMockInitialValues({kBriefingCheckedKey: ['1255:popularity:1', '1254:popularity:0']});
    var applied = 0;
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
        child: BudgetPickCard(target: 1255, loader: () async => pool, onApplied: () => applied++)))));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('budget_input')), '2500');
    await t.pump();
    expect(find.text('2세트 · 2000원 — 번호 12개를 덮음'), findsOneWidget);
    expect(find.byType(Checkbox), findsNWidgets(2));
    expect(find.byKey(const ValueKey('budget_apply')), findsNothing); // 한꺼번에 체크하는 버튼은 없음
    await t.tap(find.byKey(const ValueKey('budget_check_1255:hypothesis:0')));
    await t.pumpAndSettle();
    expect(applied, 1);
    expect((await SharedPreferences.getInstance()).getStringList(kBriefingCheckedKey),
        ['1255:popularity:1', '1254:popularity:0', '1255:hypothesis:0']); // 누른 것만 더해짐 · 다른 체크는 그대로
    await t.tap(find.byKey(const ValueKey('budget_check_1255:hypothesis:0')));
    await t.pumpAndSettle();
    expect((await SharedPreferences.getInstance()).getStringList(kBriefingCheckedKey), ['1255:popularity:1', '1254:popularity:0']);
  });
}
