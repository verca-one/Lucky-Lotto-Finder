import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_app/services/research/briefing_hit_check.dart';
import 'package:flutter_app/widgets/last_round_prize_line.dart';

HitGroup _g(String key, List<int?> ranks) => HitGroup(kHitGroups.firstWhere((d) => d.key == key),
    sets: [for (final r in ranks) HitSet(const [1, 2, 3, 4, 5, 6], rank: r)]);

void main() {
  final r1252 = HitRound(round: 1252, drawDate: '2026-11-28', win: const [1, 2, 3, 4, 5, 6], bonus: 7, groups: [
    _g('official', [5, null]),
    _g('popularity', [null, 4]),
    _g('purchase', [null]),
    _g('hypothesis', [5]),
  ]);
  final next = HitRound(round: 1253, groups: [_g('official', [null])]); // 추첨 전

  test('지난 회차 당첨확인 — 산 번호(체크한 세트만)와 전체 금액, 일요일 23시 KST 까지만', () {
    final sun22 = DateTime.utc(2026, 11, 29, 13); // 일 22:00 KST
    final t = lastRoundPrizeText([next, r1252], sun22, checked: {'1252:popularity:0', '1252:popularity:1', '1252:hypothesis:0', '1251:official:0'})!;
    expect(t.$1, '1252회 당첨확인 — 산 번호 3세트 55,000원 · 전체 6세트 60,000원 (4등 1장 · 5등 2장)');
    expect(lastRoundPrizeText([next, r1252], sun22, checked: {'1252:official:0'})!.$1, startsWith('1252회 당첨확인 — 산 번호 1세트 5,000원 ·'));
    expect(t.$2, isTrue);
    expect(lastRoundPrizeText([next, r1252], DateTime.utc(2026, 11, 29, 14)), isNull); // 일 23:00 KST
    final lose = HitRound(round: 1252, drawDate: '2026-11-28', win: const [1, 2, 3, 4, 5, 6], groups: [_g('popularity', [null])]);
    expect(lastRoundPrizeText([lose], sun22)!.$1, '1252회 당첨확인 — 산 번호 체크 없음 · 전체 1세트 낙첨');
  });

  testWidgets('엔진 브리핑 상자 줄', (t) async {
    SharedPreferences.setMockInitialValues({});
    await t.pumpWidget(MaterialApp(home: Scaffold(body: LastRoundPrizeLine(
        loader: () async => [r1252], clock: () => DateTime.utc(2026, 11, 28, 13)))));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('last_round_prize')), findsOneWidget);
  });
}
