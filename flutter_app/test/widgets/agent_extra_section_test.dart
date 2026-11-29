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
    expect(find.textContaining('경기 부천시 · 기록 20건'), findsOneWidget);

    SharedPreferences.setMockInitialValues({'favorite_regions': ['경기 화성시']});
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
        child: AgentExtraSection(key: const ValueKey('b'), lottery: 'pension', color: Colors.orange, loader: () async => data())))));
    await t.pumpAndSettle();
    expect(find.text('지금 보는 곳: 즐겨찾기 지역'), findsOneWidget);
    expect(find.textContaining('경기 화성시 · 기록 8건'), findsOneWidget);
  });
}
