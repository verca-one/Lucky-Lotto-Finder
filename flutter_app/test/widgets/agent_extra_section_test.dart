// 연금 · 스피또 지방장 — 기본 지역: 고른 지역 → 즐겨찾기 지역 → 기록 많은 지역
import 'package:flutter/material.dart';
import 'package:flutter_app/widgets/agent_extra_section.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  AgentExtraRegion reg(String id, int events) => AgentExtraRegion(id, const [], 3, events, 0, 0);
  final regions = [reg('경기|부천시', 20), reg('경기|화성시', 8), reg('서울|강북구', 5)];
  AgentExtraData data() => AgentExtraData(AgentExtraBoard('연금복권', 'ok', '회', 343, regions, 7, 96), const []);

  test('즐겨찾기 지역과 맞는 지방장 — 띄어쓰기 · 구분자 무시, 시·군·구만 적어도 맞음', () {
    expect(defaultRegion(regions, ['경기 화성시'])?.id, '경기|화성시');
    expect(defaultRegion(regions, ['강북구'])?.id, '서울|강북구');
    expect(defaultRegion(regions, ['제주']), isNull);
    expect(defaultRegion(regions, const []), isNull);
  });

  testWidgets('즐겨찾기 없으면 기록 많은 지역(이유 표시) · 즐겨찾기 있으면 그 지역', (t) async {
    SharedPreferences.setMockInitialValues({});
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
        child: AgentExtraSection(lottery: 'pension', color: Colors.orange, loader: () async => data())))));
    await t.pumpAndSettle();
    expect(find.textContaining('기록이 가장 많은 지역'), findsOneWidget);
    expect(find.textContaining('부천시 · 기록 20건'), findsOneWidget);
    expect(find.textContaining('경기 부천시'), findsNothing);   // 도는 따로 드롭다운
    // 도를 서울로 바꾸면 시·군·구 목록도 서울 것으로
    await t.tap(find.byKey(const ValueKey('agent_extra_sido_연금복권')));
    await t.pumpAndSettle();
    await t.tap(find.text('서울').last);
    await t.pumpAndSettle();
    expect(find.textContaining('강북구 · 기록 5건'), findsOneWidget);
    expect(find.text('지금 보는 곳: 고른 지역'), findsOneWidget);

    SharedPreferences.setMockInitialValues({'favorite_regions': ['경기 화성시']});
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
        child: AgentExtraSection(key: const ValueKey('b'), lottery: 'pension', color: Colors.orange, loader: () async => data())))));
    await t.pumpAndSettle();
    expect(find.text('지금 보는 곳: 즐겨찾기 지역'), findsOneWidget);
    expect(find.textContaining('화성시 · 기록 8건'), findsOneWidget);
  });

  test('판매점 주소 → 지방장 지역 (도 이름 줄임 · 구까지 있으면 구 먼저)', () {
    final rs = [...regions, reg('충북|청주시 흥덕구', 2), reg('충북|청주시', 3)];
    expect(regionFromAddress(rs, '경기도 부천시 소사구 경인로 251-5')?.id, '경기|부천시');
    expect(regionFromAddress(rs, '서울특별시 강북구 도봉로 1')?.id, '서울|강북구');
    expect(regionFromAddress(rs, '충청북도 청주시 흥덕구 1')?.id, '충북|청주시 흥덕구');
    expect(regionFromAddress(rs, '부산 해운대구 1'), isNull);
  });

  testWidgets('[내 위치] 누르면 가까운 판매점 주소의 지방장으로', (t) async {
    SharedPreferences.setMockInitialValues({});
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: AgentExtraSection(
        lottery: 'pension', color: Colors.orange, loader: () async => data(), locate: () async => '서울 강북구 도봉로 1')))));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('agent_extra_here_연금복권')));
    await t.pumpAndSettle();
    expect(find.textContaining('강북구 · 기록 5건'), findsOneWidget);
    expect(find.text('내 위치: 서울 강북구'), findsOneWidget);
  });
}
