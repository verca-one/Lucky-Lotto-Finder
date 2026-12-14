import 'package:flutter_app/services/research/briefing_hit_check.dart';
import 'package:flutter_app/widgets/briefing_ten_card.dart';
import 'package:flutter_test/flutter_test.dart';

HitGroup g(String key, int n, {int hits = 0}) => HitGroup(kHitGroups.firstWhere((d) => d.key == key), sets: [
      for (var i = 0; i < n; i++) HitSet([for (var k = 1; k <= 6; k++) i * 6 + k], hits: [for (var k = 0; k < hits; k++) k + 1]),
    ]);

void main() {
  final next = HitRound(round: 1260, groups: [g('council_muse', 5), g('council_gpt', 5), g('council_claude', 5), g('no_overlap', 5)]);

  test('10세트 — 기본 몫 뮤즈 3 · 지피티 3 · 클로드 2 · 안겹침 2 · 등록 안 된 몫은 빠짐', () {
    expect(tenAllocation([next]), kTenBase);
    final p = tenPicks([next], 1260);
    expect(p.length, 10);
    expect(p.first.$1, '1260:council_muse:0');
    expect(p.last.$2, '안겹침 2');
    expect(tenPicks([HitRound(round: 1260, groups: [g('council_muse', 5)])], 1260).length, 3); // 안겹침은 수요일 뒤
  });

  test('성적이 우연 아래인 엔진은 1세트를 안겹침으로 — 4회차 이상 채점됐을 때만', () {
    HitRound past(int r, int gptHits) => HitRound(round: r, win: const [1, 2, 3, 4, 5, 6], groups: [
          g('council_muse', 5, hits: 1), g('council_gpt', 5, hits: gptHits), g('council_claude', 5, hits: 1)]);
    expect(tenAllocation([next, for (var r = 1259; r > 1256; r--) past(r, 0)]), kTenBase); // 3회차뿐
    final a = tenAllocation([next, for (var r = 1259; r > 1255; r--) past(r, 0)]);
    expect(a, {'council_muse': 3, 'council_gpt': 2, 'council_claude': 2, 'no_overlap': 3});
    expect(a.values.reduce((x, y) => x + y), 10);
  });
}
