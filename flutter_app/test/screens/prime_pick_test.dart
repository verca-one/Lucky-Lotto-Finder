import 'package:flutter_app/screens/prime_screen.dart';
import 'package:flutter_app/widgets/budget_pick_card.dart' show BudgetSet;
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('프라임 추천번호 — 본 브리핑 세트 중 5세트 · 같은 회차는 같은 5세트 · 모자라면 있는 만큼', () {
    final pool = <BudgetSet>[for (var i = 0; i < 17; i++) ('1256:x:$i', '묶음 $i', [i + 1, i + 2, i + 3, i + 4, i + 5, i + 6])];
    final a = primePick(pool, 1256);
    expect(a.length, 5);
    expect(primePick(pool, 1256), a);
    expect(a.every((s) => pool.any((p) => p.$3 == s)), true);
    expect(primePick(pool.take(3).toList(), 1256).length, 3);
  });
}
