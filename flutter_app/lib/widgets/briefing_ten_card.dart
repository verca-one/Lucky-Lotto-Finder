// 본 브리핑 '이번 회차 번호 10세트' (2026-12-15 사용자 지시) — 삼안엔진(뮤즈 · 지피티 · 클로드) + 안겹침.
//   기본 몫: 뮤즈 3 · 지피티 3 · 클로드 2 · 안겹침 2. 삼안엔진의 실전 성적이 나쁘면(최근 8회차 중 4회차 이상 채점 · 세트당 0.80 미만)
//   그 엔진 몫을 1세트 줄여 안겹침에 준다 (엔진마다 최소 1세트). 등록본에서 앞에서부터 그 수만큼 보여 준다.
//   앱은 계산 · 서버 저장을 하지 않는다 — 사전 등록 장부(BriefingHitCheck)를 읽어 고르기만 한다.
import 'package:flutter/material.dart';

import '../services/research/briefing_hit_check.dart';
import 'briefing_set_marks.dart';
import 'budget_pick_card.dart';
import 'purchase_recommend_card.dart' show lottoBall;

const kTenBase = {'council_muse': 3, 'council_gpt': 3, 'council_claude': 2, 'no_overlap': 2};
const kTenNames = {'council_muse': '뮤즈', 'council_gpt': '지피티', 'council_claude': '클로드', 'no_overlap': '안겹침'};
const _colors = {'council_muse': Color(0xFF6A1B9A), 'council_gpt': Color(0xFF00897B), 'council_claude': Color(0xFFD84315), 'no_overlap': Color(0xFF00695C)};

/// 몫 정하기 (순수 함수) — 엔진별 최근 8개 채점 회차의 세트당 맞은 개수가 0.80 미만(4회차 이상일 때)이면 1세트를 안겹침으로
Map<String, int> tenAllocation(List<HitRound> rounds) {
  final out = {...kTenBase};
  for (final key in ['council_muse', 'council_gpt', 'council_claude']) {
    var n = 0, sets = 0, hits = 0;
    for (final r in rounds.where((r) => r.drawn)) {
      final g = r.groups.where((g) => g.def.key == key && g.registered).firstOrNull;
      if (g == null) continue;
      if (++n > 8) break;
      sets += g.sets.length;
      hits += g.sets.fold(0, (a, s) => a + s.hits.length);
    }
    if (n >= 4 && hits / sets < 0.8 && out[key]! > 1) {
      out[key] = out[key]! - 1;
      out['no_overlap'] = out['no_overlap']! + 1;
    }
  }
  return out;
}

/// 이번 회차 10세트 (순수 함수) — (체크 id, 이름, 번호). 아직 등록 안 된 몫은 빠진다
List<BudgetSet> tenPicks(List<HitRound> rounds, int target) {
  final r = rounds.where((x) => x.round == target).firstOrNull;
  if (r == null) return const [];
  final alloc = tenAllocation(rounds);
  return [
    for (final key in kTenBase.keys)
      for (final (i, s) in (r.groups.where((g) => g.def.key == key).firstOrNull?.sets ?? const <HitSet>[]).take(alloc[key]!).indexed)
        ('$target:$key:$i', '${kTenNames[key]} ${i + 1}', s.numbers),
  ];
}

class BriefingTenCard extends StatelessWidget {
  final int target;
  final List<HitRound> rounds;
  const BriefingTenCard({super.key, required this.target, required this.rounds});

  @override
  Widget build(BuildContext context) {
    final alloc = tenAllocation(rounds);
    final picks = tenPicks(rounds, target);
    return Column(key: const ValueKey('briefing_ten'), crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('몫: ${[for (final k in kTenBase.keys) '${kTenNames[k]} ${alloc[k]}'].join(' · ')}'
          '${alloc['no_overlap'] != kTenBase['no_overlap'] ? ' (성적이 우연 아래인 엔진의 몫을 안겹침으로 옮김)' : ''}',
          key: const ValueKey('ten_alloc'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
      const SizedBox(height: 6),
      for (final key in kTenBase.keys) ...[
        () {
          final mine = picks.where((p) => p.$1.split(':')[1] == key).toList();
          final c = _colors[key]!;
          return Container(
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: c.withValues(alpha: 0.35))),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${kTenNames[key]} ${key == 'no_overlap' ? '추천번호' : '엔진'} · ${alloc[key]}세트',
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900, color: c)),
              if (mine.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(key == 'no_overlap' ? '수요일 0시 이후에 나옵니다 (제미나이 · 비인기를 보고 채움)' : '월요일 공개 뒤 서버가 등록합니다',
                      style: TextStyle(fontSize: 12, color: Colors.orange.shade900)),
                ),
              for (final p in mine)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: BriefingSetMarks(id: p.$1, numbers: p.$3, child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [for (final n in p.$3) lottoBall(n, size: 28)],
                  )),
                ),
            ]),
          );
        }(),
      ],
    ]);
  }
}
