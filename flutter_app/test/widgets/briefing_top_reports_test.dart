// 엔진 브리핑 맨 위 보고 — 수집 현황 · 지방장 적중 · 연구 요약 · 숨은 명당
import 'package:flutter/material.dart';
import 'package:flutter_app/services/research/agent_research_repository.dart';
import 'package:flutter_app/services/research/round_debrief.dart';
import 'package:flutter_app/services/round_status_service.dart';
import 'package:flutter_app/widgets/agent_hidden_stores_card.dart';
import 'package:flutter_app/widgets/briefing_top_reports.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

DateTime kst(int d, int h, int m) => DateTime.utc(2026, 10, d, h, m).subtract(const Duration(hours: 9));

RoundCardInfo card(String type, int round, int day, RoundStatus st) =>
    RoundCardInfo(type: type, round: round, drawDate: DateTime(2026, 10, day), status: st);

AgentDelivery dl(String agent, String code, int rank, double p, {int first = 0, int? since = 10}) => AgentDelivery.fromRow({
      'target_round': 1248, 'agent_id': agent, 'store_code': code, 'rank': rank, 'p_first': p, 'store_name': code,
      'history': {'first': first, 'second': 3, 'rounds_since_last': since},
    });

void main() {
  test('수집 현황 문장 — 완료 · 번호만 · 3시간 넘으면 지연 · 추첨 전', () {
    final now = kst(31, 22, 0);
    expect(collectLine('로또', card('lotto', 1248, 31, RoundStatus.complete), now).$1, '로또 1248회 — 당첨번호 ✓ · 판매점 ✓ 수집 완료');
    final n = collectLine('로또', card('lotto', 1248, 31, RoundStatus.numbersReady), now);
    expect(n, ('로또 1248회 — 당첨번호 ✓ · 판매점 수집 대기 (추첨 후 1시간 25분)', false));
    final late = collectLine('로또', card('lotto', 1248, 31, RoundStatus.awaiting), kst(31, 23, 59));
    expect(late.$2, isTrue);
    expect(late.$1, endsWith('· 지연'));
    expect(collectLine('연금', card('pension', 340, 29, RoundStatus.scheduled), kst(29, 10, 0)).$1, '연금 340회 — 추첨 전');
  });

  testWidgets('수집 현황 상자 — 지연이면 주황 · 안내 · 늦은 수집만 [수동 실행] → 요청', (tester) async {
    final asked = <String>[];
    expect(crawlKind(card('lotto', 1248, 31, RoundStatus.awaiting), kst(31, 23, 59)), 'lotto_numbers');
    expect(crawlKind(card('lotto', 1248, 31, RoundStatus.numbersReady), kst(31, 22, 0)), isNull); // 아직 3시간 안 됨
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: CollectStatusReport(
      clock: () => kst(31, 23, 59),
      requester: (k) async => asked.add(k),
      loader: () async => [('로또', card('lotto', 1248, 31, RoundStatus.numbersReady)), ('연금', card('pension', 339, 29, RoundStatus.complete))],
    ))));
    await tester.pump();
    expect(find.byKey(const ValueKey('crawl_run_pension_stores')), findsNothing); // 수집 끝난 쪽은 버튼 없음
    await tester.tap(find.byKey(const ValueKey('crawl_run_lotto_stores')));
    await tester.pump();
    expect(asked, ['lotto_stores']);
    expect(find.textContaining('로또 요청됨'), findsOneWidget);
    expect(find.byKey(const ValueKey('collect_status_report')), findsOneWidget);
    expect(find.textContaining('로또 1248회 — 당첨번호 ✓ · 판매점 수집 대기'), findsOneWidget);
    expect(find.text('• 연금 339회 — 당첨번호 ✓ · 판매점 ✓ 수집 완료'), findsOneWidget);
    expect(find.textContaining('서버 예약 실행이 밀리는 중'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  test('지방장 적중 — TOP5 중 1·2등 난 판매점만 · 1등 먼저', () {
    final d = AgentDebrief.fromPayload({
      'round': 1247, 'next': 1248, 'summary': {},
      'agents': [
        {'id': '강원|영월군', 'label': '강원 영월군', 'prev': [['A', '영월복권', 3, 0.01, 2], ['B', '없음', 1, 0.02, 0]]},
        {'id': '서울|노원구', 'label': '서울 노원구', 'prev': [['C', '스파', 1, 0.03, 1]]},
        {'id': 'internet', 'label': '인터넷', 'prev': [['D', '인터넷', 1, 0.09, 0]]},
      ],
    });
    expect(agentHits(d), [('서울 노원구', '스파', 1, 1), ('강원 영월군', '영월복권', 2, 3)]);
  });

  test('연구 요약 — ③④⑤⑥ 문장 · 근거 수치(p값) 없음', () {
    final b = AgentBriefing(payload: {
      'famous_cycles': {'tested': 108, 'by_status': {'rejected': 41, 'weakened': 40, 'researching': 27},
        'examples': [{'summary': '행운의집 당첨 간격 5~26회 구간에 재당첨 증가', 'test_p': 0.027}]},
      'cowin': {'counts': {'store_pairs': 512, 'region_pairs': 0}, 'store_pairs': []},
      'lead_lag': {'counts': {'a': 3250, 'b': 2619}, 'examples': [{'summary': '전남|순천시 1등 +2회 후 서울|관악구 1등 증가'}]},
      'shared': {'templates': 12, 'new_this_checkpoint': 3, 'conflicts': 0},
    }, targetRound: 1248);
    final l = agentDigestLines(b);
    expect(l.length, 4);
    expect(l[0], startsWith('유명 명당 반복 당첨 — 108곳 살펴봄 ('));
    expect(l[0], contains('행운의집'));
    expect(l[1], contains('512건'));
    expect(l[2], contains('5869건'));
    expect(l[3], '새로 공유된 가설 — 지방장끼리 공유한 가설 12종, 이번에 새로 3건.');
    expect(l.any((x) => x.contains('p=') || x.contains('0.027')), isFalse);
  });

  test('숨은 명당 — 유명(1등 3회↑ · 전국 상위) · 인터넷 · 2년 넘게 조용한 곳 제외 · 시·도마다 1곳 · 확률×가설 배수 순', () {
    final all = [
      dl('서울|노원구', 'famous', 1, 0.05, first: 5),
      dl('서울|강남구', 'top20', 1, 0.04),
      dl('internet', 'net', 1, 0.09),
      dl('강원|영월군', 'old', 1, 0.03, since: 200),
      dl('서울|송파구', 's1', 2, 0.02),
      dl('서울|마포구', 's2', 1, 0.018),
      dl('경북|안동시', 'k1', 3, 0.01),
      dl('전남|순천시', 'j1', 2, 0.009),
    ];
    final r = pickHiddenStores(all, {'top20'}, (c) => c == 'j1' ? 1.5 : 1.0);
    expect(r.map((h) => h.d.storeCode), ['s1', 'j1', 'k1']);
    expect(r[1].value, closeTo(0.0135, 1e-9));
  });

  testWidgets('지방장 적중 아래 — 다음 회차 지방장 추천점(접힘 → 누르면 펼침) · 맞힌 지방장 TOP3만', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final d = AgentDebrief.fromPayload({
      'round': 1247, 'next': 1248, 'summary': {},
      'agents': [
        {'id': '서울|노원구', 'label': '서울 노원구', 'prev': [['C', '스파', 1, 0.03, 1]],
          'next': [['C', '스파', 1, 0.03, 'kept', 1], ['E', '새가게', 2, 0.02, 'new', null], ['F', '넷째', 4, 0.01, 'new', null]]},
        {'id': '부산|동구', 'label': '부산 동구', 'prev': [['X', '빗나감', 1, 0.03, 0]], 'next': [['Y', '안보임', 1, 0.03, 'kept', 1]]},
      ],
    });
    final picks = agentNextPicks(d);
    expect(picks, [('서울 노원구', '스파', 1, false, 'C'), ('서울 노원구', '새가게', 2, true, 'E')]);
    // 가까운 순 — 거리 모르는 곳은 뒤
    expect(sortByDistance(picks, {'E': 300}).map((p) => p.$5), ['E', 'C']);
    expect(sortByDistance(picks, {'C': 900, 'E': 300}).map((p) => p.$5), ['E', 'C']);
    expect(distText(850), '850m');
    expect(distText(1234), '1.2km');
    expect(distText(23456), '23km');
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: AgentHitsReport(loader: () async => d)))));
    await tester.pumpAndSettle();
    // 접힌 채로는 숫자만 — 누르면 목록과 다음 회차 추천점(가까운 순 버튼)이 보임
    expect(find.text('로또 지방장 적중 · 1247회 — 1등 1곳 · 2등 0곳'), findsOneWidget);
    expect(find.text('서울 노원구 · 스파'), findsNothing);
    expect(find.text('다음 회차(로또 1248회) 지방장 추천점 · 2곳'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('agent_hits_toggle')));
    await tester.pumpAndSettle();
    expect(find.text('서울 노원구 · 스파'), findsOneWidget);
    expect(find.text('가까운 순'), findsOneWidget);
    expect(find.text('다음 회차(로또 1248회) 지방장 추천점 · 2곳'), findsOneWidget);
    expect(find.text('서울 노원구 · 새가게'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('agent_next_toggle')));
    await tester.pumpAndSettle();
    expect(find.text('서울 노원구 · 새가게'), findsOneWidget);
    expect(find.text('부산 동구 · 안보임'), findsNothing);
    expect(find.byKey(const ValueKey('fav_star_E')), findsOneWidget); // ★ 즐겨찾기
  });

  test('연구 흐름 경고 — 당첨자 수 하루 넘게 미수집 · ④ 화 17시 · ② 수 0시 뒤 6시간 넘게 미등록 · 복기 제미나이 실패', () {
    DateTime nov(int d, int h) => DateTime.utc(2026, 11, d, h).subtract(const Duration(hours: 9)); // KST
    const stuck = PipelineSnapshot(latestWin: 1250, prizeLatest: 1248, hasHypothesis: false, hasPopularity: false);
    expect(pipelineWarnings(stuck, nov(15, 10)), isEmpty); // 추첨(11/14 20:35) 뒤 하루 안 됨
    final day = pipelineWarnings(stuck, nov(15, 22));
    expect(day, ['당첨자 수 1250회 미수집 (저장된 최신 1248회) — 비인기 · 안겹침 번호가 기다립니다. 서버가 다시 수집합니다.']);
    expect(pipelineWarnings(stuck, nov(16, 8)).length, 1); // 월요일 — ④ · ② 는 아직 뽑는 날이 아님
    expect(pipelineWarnings(stuck, nov(18, 0)).sublist(1), ['④ 제미나이 1251회 번호 미등록 (화요일 17시 뽑기)']); // 수 0시 (화 17시 + 7시간)
    expect(pipelineWarnings(stuck, nov(18, 7)).sublist(1),
        ['④ 제미나이 1251회 번호 미등록 (화요일 17시 뽑기)', '② 비인기 1251회 번호 미등록 (당첨자 수 대기)']); // 수 07시
    final rv = pipelineWarnings(const PipelineSnapshot(latestWin: 1250, prizeLatest: 1250, reviewSource: 'rule',
        reviewError: "Gemini API 오류: InternalServerError — Error code: 503 - high demand"), nov(17, 9));
    expect(rv.single, startsWith('추천번호 복기(1250회) — 제미나이 서버 붐빔(503)로'));
    expect(pipelineWarnings(const PipelineSnapshot(latestWin: 1250, prizeLatest: 1250, reviewSource: 'gemini'), nov(17, 9)), isEmpty);
  });

  testWidgets('연구 흐름 경고 상자 — 문제 있을 때만 보임', (tester) async {
    final now = DateTime.utc(2026, 11, 17, 15); // 수 0시 KST — 화 17시 뒤 6시간 지남
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: PipelineAlertReport(clock: () => now,
        loader: () async => const PipelineSnapshot(latestWin: 1250, prizeLatest: 1250)))));
    await tester.pump();
    expect(find.byKey(const ValueKey('pipeline_alert_report')), findsNothing);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: PipelineAlertReport(key: const ValueKey('b'), clock: () => now,
        loader: () async => const PipelineSnapshot(latestWin: 1250, prizeLatest: 1248, hasHypothesis: false)))));
    await tester.pump();
    expect(find.byKey(const ValueKey('pipeline_alert_report')), findsOneWidget);
    expect(find.textContaining('④ 제미나이 1251회 번호 미등록'), findsOneWidget);
  });
}
