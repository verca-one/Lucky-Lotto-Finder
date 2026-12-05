import 'package:flutter/material.dart';
import 'package:flutter_app/screens/purchased_tickets_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('구입복권 탭 — 구매번호 입력 · 구매한 번호 목록이 이 탭에', (t) async {
    SharedPreferences.setMockInitialValues({});
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: PurchasedTicketsScreen())));
    await t.pumpAndSettle();
    expect(find.text('구매번호 입력'), findsOneWidget);
    expect(find.byKey(const ValueKey('purchase_add')), findsOneWidget);
    expect(find.text('구매한 번호 (0)'), findsOneWidget);
    expect(find.byKey(const ValueKey('tickets_win_image')), findsNothing);
  });
}
