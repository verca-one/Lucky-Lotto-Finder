import 'package:flutter/material.dart';
import 'package:flutter_app/screens/admin_three_eyes_screen.dart';
import 'package:flutter_app/services/research/briefing_hit_check.dart';
import 'package:flutter_test/flutter_test.dart';

HitGroup g(String key, List<HitSet> sets) => HitGroup(kHitGroups.firstWhere((d) => d.key == key), sets: sets);

void main() {
  final rounds = [
    HitRound(round: 1256, groups: [g('council_muse', [const HitSet([2, 6, 9, 26, 32, 33])])]), // 추첨 전
    HitRound(round: 1255, win: const [2, 6, 32, 40, 41, 42], bonus: 7, groups: [
      g('council_muse', [const HitSet([2, 6, 9, 26, 32, 33], hits: [2, 6, 32], rank: 5), const HitSet([1, 3, 5, 7, 9, 11])]),
    ]),
  ];

  test('엔진 실전 성적 — 추첨 끝난 회차만 · 등록 없는 엔진은 0', () {
    expect(engineRecord(rounds, 'council_muse'), (1, 2, 3, 1));
    expect(engineRecord(rounds, 'council_gpt'), (0, 0, 0, 0));
  });

  testWidgets('삼안엔진 화면 — 세 엔진 · 이번 회차 번호 · 실전 성적', (t) async {
    t.view.physicalSize = const Size(1080, 4000);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: AdminThreeEyesScreen(loader: () async => rounds, detailLoader: () async => {
          'council_muse': {
            'target_round': 1256, 'prev_bonus': 23, 'core': [2, 6, 32], 'version': 'muse-2',
            'numbers': [{'n': 2, 'used': 5, 'bonus': 38, 'main': 160, 'with_prev_bonus': 20, 'gap': 3, 'gap_rate': 0.141, 'end10': 7}],
            'backtest': [{'avg': 0.847, 'ge3': 40, 'sets': 1250}, {'avg': 0.853, 'ge3': 146, 'sets': 4775}],
          },
        }, logLoader: () async => {
          'council_muse': [(1256, {'status': 'rejected', 'version': 'muse-3', 'observe': '고정수가 두 번 맞음', 'reason': '직전 보너스 할인을 줄임',
            'note': '두 구간 모두에서 지금 버전을 넘지 못함',
            'backtest': {'cur': [{'avg': 0.847}, {'avg': 0.853}], 'new': [{'avg': 0.81}, {'avg': 0.86}]}})],
        })));
    await t.pumpAndSettle();
    for (final n in ['지피티 엔진', '뮤즈 엔진', '클로드 엔진']) {
      expect(find.text(n), findsOneWidget);
    }
    expect(find.text('1256회 번호 · 1세트 (본 브리핑 몫만큼만 만듭니다)'), findsOneWidget);
    expect(find.text('실전 성적 — 1회차 · 2세트 · 세트당 1.50개 (우연 0.80) · 3개 이상 1세트'), findsOneWidget);
    expect(find.textContaining('아직 등록 전'), findsNWidgets(2));
    expect(find.textContaining('연구소: 1256회 · 조수 안 탈락'), findsOneWidget);
    expect(evolveLine(1264, {'status': 'promoted', 'version': 'muse-3', 'note': '실전 8회차 — 후보 0.90개 · 지금 버전 0.80개'}),
        '1264회 · 새 버전 muse-3 로 올림 — 실전 8회차 — 후보 0.90개 · 지금 버전 0.80개');
    // 엔진 화면 — 부속 다섯 탭
    await t.tap(find.byKey(const ValueKey('eye_lab_council_muse')));
    await t.pumpAndSettle();
    expect(find.text('뮤즈 엔진 · muse-2'), findsOneWidget);
    for (final tab in ['번호', '알고리즘', '근거', '채점', '연구소']) {
      expect(find.widgetWithText(Tab, tab), findsOneWidget);
    }
    expect(find.text('1256회 번호 · 1세트'), findsOneWidget);
    await t.tap(find.widgetWithText(Tab, '알고리즘'));
    await t.pumpAndSettle();
    expect(find.textContaining('3. 점수 = ① − 0.3 × ② − 0.4 × ③'), findsOneWidget);
    await t.tap(find.widgetWithText(Tab, '근거'));
    await t.pumpAndSettle();
    expect(find.text('2 ★ (5)'), findsOneWidget);
    expect(find.text('14.1%'), findsOneWidget);
    await t.tap(find.widgetWithText(Tab, '채점'));
    await t.pumpAndSettle();
    expect(find.text('1255회: 3개(5등) · 0개'), findsOneWidget);
    expect(find.text('51~300회: 세트당 0.847개 · 3개 이상 40세트 / 1250세트'), findsOneWidget);
    await t.tap(find.widgetWithText(Tab, '연구소'));
    await t.pumpAndSettle();
    expect(find.text('관찰: 고정수가 두 번 맞음'), findsOneWidget);
    expect(find.text('채점(51~300회 / 301회~, 세트당 맞은 개수): 지금 0.847 / 0.853 → 고친 안 0.810 / 0.860'), findsOneWidget);
  });
}
