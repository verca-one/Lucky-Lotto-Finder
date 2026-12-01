// 연금복권 · 스피또 탭 — 관리자 브리핑 · 일반 모드 추천
import 'package:flutter/material.dart';
import 'package:flutter_app/models/lottery_store.dart';
import 'package:flutter_app/services/research/pension_briefing.dart';
import 'package:flutter_app/widgets/pension_briefing_view.dart';
import 'package:flutter_app/widgets/speetto_briefing_view.dart';
import 'package:flutter_app/widgets/winning_number_boxes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _waiting = <String, dynamic>{
  'target_round': 338, 'latest_round': 337, 'draw_date': '2026-10-22', 'numbers_entered': 1,
  'engine': {'status': 'waiting', 'note': '당첨번호 1회 입력 — 50회부터 가동 (관리자 → 연금복권 당첨번호 입력)'},
  'stores': {'status': 'ok', 'rule': '연금 1·2등 판매점 기록 반감기 100회 감쇠', 'stores': [
    {'name': '하당복권방', 'region': '전남광주 목포시', 'first': 3, 'second': 2, 'last_round': 336, 'p_next': 0.0273},
  ]},
  'track': {'status': 'waiting', 'note': '제미나이 연금 가설이 아직 없습니다 (매일 17시 AI 전략기획부)'},
};

final _ok = <String, dynamic>{
  'target_round': 338, 'draw_date': '2026-10-22',
  'engine': {'status': 'ok', 'tickets': [{'group': 4, 'number': '586358'}], 'rule': '최근 당첨번호 자리별 숫자 빈도 기반 추천'},
  'stores': [{'store_code': '74660469', 'name': '하당복권방', 'region': '전남광주 목포시', 'first': 3, 'second': 2, 'last_round': 336}],
  'track': {'status': 'ok', 'tickets': [{'group': 2, 'number': '147599'}],
    'hypotheses': ['직전 1등 번호에 같은 숫자 반복일 때 1등 번호 5~9 숫자 개수가 높다']},
  'disclaimer': '모든 추천은 참고용입니다.',
};

void main() {
  testWidgets('관리자 연금 탭 — 엔진 대기(입력 바로가기) · 명당 · 가설 대기', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: PensionBriefingView(
        loader: () async => PensionBriefing.fromPayload(_waiting)))));
    await tester.pumpAndSettle();
    expect(find.text('338회 추천 · 2026-10-22 (목)'), findsOneWidget);
    expect(find.textContaining('50회부터 가동'), findsOneWidget);
    expect(find.byKey(const ValueKey('pension_input_shortcut')), findsOneWidget);
    expect(find.text('하당복권방'), findsOneWidget);
    expect(find.text('당첨확률 추정치: 2.73%'), findsOneWidget);
    await tester.scrollUntilVisible(find.textContaining('제미나이 연금 가설이 아직 없습니다'), 200);
    expect(find.textContaining('제미나이 연금 가설이 아직 없습니다'), findsOneWidget);
  });

  testWidgets('관리자 연금 탭 — 맨 위 살 곳 · 살 것 (제미나이 아이디어 · 조 · 끝자리 · 성적)', (tester) async {
    final p = Map<String, dynamic>.from(_waiting)
      ..['buy'] = {
        'status': 'ok', 'source': 'gemini', 'groups': [4, 5], 'last1': 3, 'last2': ['13', '33'],
        'why': ['[확률적+패턴적] 최근 4조가 몰림'],
        'stores': [{'store_code': 'A', 'name': '대박복권방', 'region': '서울 강남구', 'p_next': 0.012}],
        'ideas': [{'lens': '확률적', 'idea': 'a', 'groups': [4], 'last1': 3, 'last2': ['13']},
                  {'lens': '행운적', 'idea': '생일 숫자', 'groups': [1], 'last1': 7, 'last2': ['27']}],
        'record': {'group': [2, 1]}, 'chance': {'group': 0.4, 'last1': 0.1, 'last2': 0.02},
        'backtest': {'rounds': 150, 'group': 58, 'last1': 14, 'last2': 1},
      };
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: PensionBriefingView(loader: () async => PensionBriefing.fromPayload(p)))));
    await tester.pumpAndSettle();
    expect(find.text('이번 주 살 곳 · 살 것'), findsOneWidget);
    expect(find.text('4조 · 5조'), findsOneWidget);
    expect(find.text('13 · 33'), findsOneWidget);
    expect(find.text('제미나이 아이디어'), findsOneWidget);
    expect(find.textContaining('1. 대박복권방'), findsOneWidget);
    expect(find.textContaining('[행운적]'), findsOneWidget);
    expect(find.textContaining('실전 조 1/2 (우연 0.8)'), findsOneWidget);
    expect(tester.getTopLeft(find.text('이번 주 살 곳 · 살 것')).dy < tester.getTopLeft(find.text('연금 번호 엔진')).dy, isTrue);
  });

  testWidgets('제미나이가 못 하면 번호 · 살 곳을 내지 않음 (스피또 추리 · 연금 살 곳)', (tester) async {
    final sp = SpeettoBriefing.fromPayload({'games': [], 'infer': {'source': 'rule', 'games': [
      {'game': 'SP1000', 'label': '스피또1000', 'pick_edition': 112, 'why': '계산', 'picks': [{'name': '스파', 'why': '과거'}]}]}});
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: SpeettoInferCard(loader: () async => sp)))));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('speetto_infer_wait')), findsOneWidget);
    expect(find.textContaining('스파'), findsNothing);
    final p = Map<String, dynamic>.from(_waiting)..['buy'] = {'status': 'waiting_ai', 'note': '제미나이 추리 대기 — 테스트'};
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: PensionBriefingView(key: const ValueKey('pw'), loader: () async => PensionBriefing.fromPayload(p)))));
    await tester.pumpAndSettle();
    expect(find.text('제미나이 추리 대기 — 테스트'), findsOneWidget);
    expect(find.text('제미나이 추리 대기'), findsOneWidget);
  });

  testWidgets('관리자 연금 탭 — 추천번호(엔진 · 가설 트랙)가 명당보다 위', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: PensionBriefingView(
        loader: () async => PensionBriefing.fromPayload(_waiting)))));
    await tester.pumpAndSettle();
    final engine = tester.getTopLeft(find.text('연금 번호 엔진')).dy;
    final track = tester.getTopLeft(find.text('연금 가설 트랙 — 제미나이')).dy;
    final stores = tester.getTopLeft(find.textContaining('연금 명당 TOP')).dy;
    expect(engine < track && track < stores, isTrue);
  });

  testWidgets('일반 모드 연금 탭 — 상단 당첨번호 → ① 추천번호 · ② 연금 판매점(★ 저장) · 가설 트랙 없음', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: PensionBriefingView(
        admin: false, loader: () async => PensionBriefing.fromPublic(_ok),
        winningLoader: () async => const PensionLatestWinning(337, 2, '060727', '293160', '2026-10-15')))));
    await tester.pumpAndSettle();
    expect(find.text('연금복권720+ 337회 당첨번호'), findsOneWidget);
    expect(find.text('2조'), findsOneWidget);
    expect(find.text('각조'), findsOneWidget);
    expect(find.text('4조'), findsOneWidget);
    expect(find.text('추천번호'), findsOneWidget);
    expect(find.text('연금 번호 엔진'), findsNothing);
    await tester.scrollUntilVisible(find.text('하당복권방'), 200);
    expect(find.text('연금 판매점'), findsOneWidget);
    expect(find.byKey(const ValueKey('fav_star_74660469')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('fav_star_74660469')));
    await tester.pumpAndSettle();
    expect((await SharedPreferences.getInstance()).getStringList('favorite_stores'), ['74660469']);
    expect(find.textContaining('제미나이'), findsNothing);
    expect(find.textContaining('같은 숫자 반복일 때'), findsNothing);
    expect(find.byKey(const ValueKey('pension_input_shortcut')), findsNothing);
  });

  testWidgets('로또 당첨번호 공 — 6개 + 보너스', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: LottoWinningBoxes(numbers: [44, 2, 13, 3, 41, 5], bonus: 7))));
    expect(find.text('2'), findsOneWidget);
    expect(find.text('44'), findsOneWidget);
    expect(find.text('7'), findsOneWidget);
    expect(find.text('+'), findsOneWidget);
  });

  testWidgets('스피또 탭 — 데이터 정리 필요면 관리자는 사유 · 일반은 준비 중 · 정상이면 게임별 판매점 ★', (tester) async {
    final bad = SpeettoBriefing.fromPayload({'games': [
      {'game': 'speedlotto_1000', 'label': '스피또1000', 'status': 'data_invalid', 'same_ratio': 0.99, 'stores': []}]});
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SpeettoBriefingView(key: const ValueKey('s1'), loader: () async => bad))));
    await tester.pumpAndSettle();
    expect(find.textContaining('데이터 정리 필요'), findsOneWidget);
    expect(find.textContaining('스피또1000 99%'), findsOneWidget);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SpeettoBriefingView(key: const ValueKey('s2'), admin: false, loader: () async => null))));
    await tester.pumpAndSettle();
    expect(find.text('스피또 판매점 정보를 준비하고 있습니다.'), findsOneWidget);
    expect(find.textContaining('제미나이'), findsNothing);

    SharedPreferences.setMockInitialValues({});
    final ok = SpeettoBriefing.fromPayload({'games': [
      {'game': 'speedlotto_1000', 'label': '스피또1000', 'status': 'ok', 'latest_edition': 110, 'stores': [
        {'store_code': '71161762', 'name': '행운복권방', 'region': '서울 서대문구', 'first': 3, 'second': 0, 'last_edition': 110}]}]});
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SpeettoBriefingView(key: const ValueKey('s3'), admin: false, loader: () async => ok))));
    await tester.pumpAndSettle();
    expect(find.text('스피또1000 · 최근 110차'), findsOneWidget);
    expect(find.text('행운복권방'), findsOneWidget);
    expect(find.byKey(const ValueKey('fav_star_71161762')), findsOneWidget);
  });

  testWidgets('스피또 판매 현황 — 남은 1등 지수 · 출고율 · 남은 매수', (tester) async {
    final b = SpeettoBriefing.fromPayload({'games': [], 'status': {'status': 'ok', 'snap_date': '2026-10-24', 'editions': [
      {'game': 'SP500', 'edition': 48, 'ship_rate': 58, 'rnk1_total': 5, 'rnk1_left': 3, 'rnk2_total': 100, 'rnk2_left': 48,
        'prize1': '2억원', 'prize2': '1백만원', 'index': 1.429},
      {'game': 'SP2000', 'edition': 70, 'ship_rate': 28, 'rnk1_total': 8, 'rnk1_left': 8, 'rnk2_total': 24, 'rnk2_left': 21,
        'prize1': '10억원', 'index': 1.389},
      {'game': 'SP2000', 'edition': 69, 'ship_rate': 99, 'rnk1_total': 10, 'rnk1_left': 1, 'near_end': true},
    ]}});
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SpeettoBriefingView(admin: false, loader: () async => b))));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const ValueKey('speetto_edition_SP500_48')), 200);
    expect(find.text('스피또500 48회 · 판매 중'), findsOneWidget);
    expect(find.text('남은 1등 지수 1.43'), findsOneWidget);
    expect(find.text('출고율 58%'), findsOneWidget);
    expect(find.textContaining('1등(2억원) 남은 3 / 5장'), findsOneWidget);
    await tester.scrollUntilVisible(find.byKey(const ValueKey('speetto_edition_SP2000_69')), 200);
    expect(find.text('출고 거의 끝'), findsOneWidget);
  });

  testWidgets('스피또 95% 알림 — 확률 좋아진 차수만 구매 추천', (tester) async {
    final b = SpeettoBriefing.fromPayload({'games': [], 'status': {'status': 'ok', 'snap_date': '2026-10-24', 'editions': [
      {'game': 'SP1000', 'edition': 109, 'ship_rate': 100, 'rnk1_total': 12, 'rnk1_left': 2, 'prize1': '5억원', 'alert': true,
        'sold_rate': 87.6, 'unsold_tickets': 7415085, 'p1_start': 4992465, 'p1_now': 3707543, 'boost': 1.35,
        'sale_start': '2026-03-01T00:00:00+09:00', 'sale_end': '2026-12-31T23:59:00+09:00'},
      {'game': 'SP2000', 'edition': 69, 'ship_rate': 99, 'rnk1_total': 10, 'rnk1_left': 1, 'alert': true, 'boost': 0.61,
        'p1_start': 4996541, 'p1_now': 8189659},
      {'game': 'SP500', 'edition': 48, 'ship_rate': 58, 'rnk1_total': 5, 'rnk1_left': 3},
    ]}});
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: SpeettoAlertCard(loader: () async => b)))));
    await tester.pumpAndSettle();
    expect(find.text('스피또1000 109회'), findsOneWidget);
    expect(find.text('구매 추천'), findsOneWidget);
    expect(find.text('확률 낮아짐'), findsOneWidget);
    expect(find.text('1장당 1등 1/371만 (처음 1/499만 · 1.35배)'), findsOneWidget);
    expect(find.text('판매 2026-03-01 ~ 2026-12-31 · 출고율 100%'), findsOneWidget);
    expect(find.text('스피또500 48회 · 판매 중'), findsNothing);
  });

  testWidgets('스피또 95% 알림 — 해당 차수 없으면 안 보임', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SpeettoAlertCard(loader: () async => null))));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('speetto_alert')), findsNothing);
  });

  testWidgets('스피또 주변 검색 — 게임별(2000 · 1000) 원래 순위 그대로 · 20km 안만 · 거리 표시', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final b = SpeettoBriefing.fromPayload({'games': [
      {'game': 'speedlotto_2000', 'label': '스피또2000', 'status': 'ok', 'latest_edition': 70, 'stores': [
        {'store_code': 'A', 'name': '먼곳', 'region': '부산', 'first': 3, 'second': 0, 'last_edition': 70},
        {'store_code': 'B', 'name': '가까운곳', 'region': '서울', 'first': 1, 'second': 2, 'last_edition': 69}]},
      {'game': 'speedlotto_1000', 'label': '스피또1000', 'status': 'ok', 'latest_edition': 111, 'stores': [
        {'store_code': 'A', 'name': '먼곳', 'region': '부산', 'first': 6, 'second': 0, 'last_edition': 108}]}]});
    LotteryStore st(String code, double lat, double lng) => LotteryStore.fromJson(
        {'dhlottery_code': code, 'store_name': code, 'address': '주소', 'region': '', 'lottery_type': 'speedlotto_2000',
          'round': 0, 'prize_tier': '', 'latitude': lat, 'longitude': lng});
    final info = {'A': st('A', 35.18, 129.07), 'B': st('B', 37.57, 126.98)}; // 부산 · 서울
    final r = nearbyRanked(b.games, info, 37.56, 126.97);
    expect(r.map((g) => '${g.$1.label}:${[for (final x in g.$2) '${x.$1}${x.$2.code}'].join(',')}'),
        ['스피또2000:2B', '스피또1000:']); // 원래 2위 그대로 · 부산(먼곳)은 20km 밖
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: SpeettoNearbyCard(
        games: b.games, info: info, onMap: (_, _, _) async {}, locate: () async => (37.56, 126.97))))));
    await tester.tap(find.byKey(const ValueKey('speetto_nearby_search')));
    await tester.pumpAndSettle();
    expect(find.text('스피또2000 · 내 주변 20km 1곳'), findsOneWidget);
    expect(find.byKey(const ValueKey('speetto_near_speedlotto_2000_B')), findsOneWidget);
    expect(find.text('20km 안에 스피또1000 1등 판매점이 없습니다.'), findsOneWidget);
  });

  testWidgets('스피또 당첨점 추리 — 게임별 살 회차 · 한 장당 1등 · 이번 회차 1등 시·도 · 제미나이 추리 (자료 없으면 숨김)', (tester) async {
    final b = SpeettoBriefing.fromPayload({'games': [{'game': 'speedlotto_1000', 'label': '스피또1000', 'status': 'ok', 'stores': [],
        'check': {'editions': 70, 'firsts': 601, 'top10': 8, 'top50': 15}}],
      'watch': [{'game': 'SP1000', 'edition': 111, 'codes': ['A', 'B'], 'hits': 1}],
      'status': {'editions': [{'game': 'SP1000', 'edition': 112, 'ship_rate': 3.4}]},
      'infer': {'source': 'gemini', 'summary': '1000은 112회가 가장 좋습니다.', 'games': [
      {'game': 'SP1000', 'label': '스피또1000', 'pick_edition': 112, 'why': '1등이 하나도 안 나갔습니다',
        'best': {'edition': 112, 'p1_now': 4957518, 'p1_start': 4957518, 'rnk1_left': 12, 'rnk1_total': 12, 'ship_rate': 0},
        'dist': {'112': {'won': 0, 'sido': {}}, '111': {'won': 4, 'sido': {'서울': 2, '경기': 2}}},
        'picks': [{'name': '스파', 'why': '과거 1등 6회'}]},
    ]}});
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: SpeettoInferCard(loader: () async => b)))));
    await tester.pumpAndSettle();
    expect(find.text('스피또 당첨점 추리'), findsOneWidget);
    expect(find.text('제미나이 추리'), findsOneWidget);
    expect(find.text('스피또1000 · 112회 추천'), findsOneWidget);
    expect(find.text('출고 3%'), findsOneWidget); // 추천 회차 출고율 크게
    expect(find.textContaining('한 장당 1등 1/496만'), findsOneWidget);
    expect(find.text('🎯 스파 — 과거 1등 6회'), findsOneWidget);
    expect(find.textContaining('상위 10곳이 8곳'), findsOneWidget);
    expect(find.textContaining('111회 1/2곳'), findsOneWidget);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SpeettoInferCard(key: const ValueKey('n'), loader: () async => null))));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('speetto_infer')), findsNothing);
    // 제미나이 실패한 날 — 마지막 제미나이 추리 이어 씀 (날짜 · 며칠 전)
    final kept = DateTime.now().subtract(const Duration(days: 2));
    final k = SpeettoBriefing.fromPayload({'games': [], 'infer': {'source': 'gemini_kept', 'kept_from': kept.toUtc().toIso8601String(), 'games': []}});
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SpeettoInferCard(key: const ValueKey('k'), loader: () async => k))));
    await tester.pumpAndSettle();
    expect(find.text('${kept.month}/${kept.day} 제미나이 추리 (2일 전)'), findsOneWidget);
  });

  testWidgets('스피또 출고율 대시보드 — 2000 · 1000 · 500 판매 중 회차별 출고율 (최신 회차 먼저)', (tester) async {
    final b = SpeettoBriefing.fromPayload({'games': [], 'status': {'snap_date': '2026-11-21', 'editions': [
      {'game': 'SP2000', 'edition': 69, 'ship_rate': 99.2}, {'game': 'SP2000', 'edition': 70, 'ship_rate': 64.0},
      {'game': 'SP1000', 'edition': 112, 'ship_rate': 0.4},
    ]}});
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SpeettoShipBoard(b))));
    expect(find.text('출고율'), findsOneWidget);
    expect(find.text('2026-11-21 기준'), findsOneWidget);
    expect(find.text('64%'), findsOneWidget);
    expect(find.text('99%'), findsOneWidget);
    expect(tester.getTopLeft(find.text('70회')).dy, lessThan(tester.getTopLeft(find.text('69회')).dy));
    expect(find.text('0%'), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('speetto_ship_500')), matching: find.text('판매 중 회차 없음')), findsOneWidget);
  });
}
