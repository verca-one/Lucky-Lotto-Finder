// 본 브리핑 '이번 회차 번호' — 2026-12-20 사용자 지시로 회차 채점과 같은 구성으로 되돌림:
//   공식 최종 추천번호 · 비인기 · 구매예측 · 제미나이 각 5세트 = 20세트 + 뮤즈 5세트(같은 날 '뮤즈도 추가') = 25세트 (회차 검증 '추천번호 채점 (①~③ · 제미나이)' 와 같은 세트).
//   서버 몫(briefing_alloc) · 삼안엔진 · 반대로는 등록 · 채점만 계속 — 여기에는 보이지 않는다.
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../services/research/briefing_hit_check.dart';
import 'briefing_set_marks.dart';
import 'budget_pick_card.dart';
import 'purchase_recommend_card.dart' show lottoBall;

/// (묶음 key, 이름, 색) — 보여 주는 순서
const kBuyGroups = [
  ('official', '공식 최종 추천번호', Color(0xFF455A64)),
  ('popularity', '비인기 추천조합', Color(0xFF6A1B9A)),
  ('purchase', '구매예측 번호', Color(0xFF00695C)),
  ('hypothesis', '제미나이 추천번호', Color(0xFF4527A0)),
  ('council_muse', '뮤즈 엔진', Color(0xFF283593)), // 2026-12-20 사용자 지시 '뮤즈도 추가' — 서버는 뮤즈를 늘 5세트 등록 (research_council.LEAD_SETS)
];


/// 세트 수 → 금액 글자 (1세트 = 1,000원)
String buyWon(int sets) => sets == 0 ? '0원' : '$sets,000원';

/// 서버가 정한 이번 회차 몫 (없으면 null) — research_results(briefing_alloc)
Future<Map<String, dynamic>?> loadBriefingAlloc(int target) async {
  final rows = await Supabase.instance.client.from('research_results').select('payload')
      .eq('research_type', 'briefing_alloc').eq('target_round', target).limit(1);
  final l = List<Map<String, dynamic>>.from(rows as List);
  return l.isEmpty ? null : Map<String, dynamic>.from(l.first['payload'] as Map);
}

/// 묶음별 세트 수 (순수 함수) — 회차 채점과 같이 묶음마다 5세트 (서버 몫은 쓰지 않음 · 2026-12-20)
Map<String, int> buyCounts(Map<String, dynamic>? alloc) => {for (final (k, _, _) in kBuyGroups) k: 5};

/// 이번 회차에 보여 줄 세트 (순수 함수) — (체크 id, 이름, 번호). 아직 등록 안 된 묶음은 빠진다
List<BudgetSet> buyPicks(List<HitRound> rounds, int target, Map<String, dynamic>? alloc) {
  final r = rounds.where((x) => x.round == target).firstOrNull;
  if (r == null) return const [];
  final n = buyCounts(alloc);
  return [
    for (final (key, name, _) in kBuyGroups)
      for (final (i, s) in (r.groups.where((g) => g.def.key == key).firstOrNull?.sets ?? const <HitSet>[]).take(n[key]!).indexed)
        ('$target:$key:$i', '$name ${i + 1}', s.numbers),
  ];
}

/// 일반 사용자에게 나가는 제미나이 세트 수 (서버 research_public_worker.GEMINI_SETS 와 짝)
const kPublicGeminiSets = 2;

class BriefingBuyCard extends StatelessWidget {
  final int target;
  final List<HitRound> rounds;
  final Map<String, dynamic>? alloc;
  const BriefingBuyCard({super.key, required this.target, required this.rounds, this.alloc});

  static const _wait = {'popularity': '수요일 0시에 나옵니다', 'hypothesis': '화요일 17시에 제미나이가 뽑습니다'};

  @override
  Widget build(BuildContext context) {
    final n = buyCounts(alloc);
    final picks = buyPicks(rounds, target, alloc);
    final total = n.values.fold(0, (a, b) => a + b);
    return Column(key: const ValueKey('briefing_buy'), crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('이번 주 추천번호 ${buyWon(total)} ($total세트)',
          key: const ValueKey('buy_total'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: Color(0xFFBF360C))),
      Text('공식 · 비인기 · 구매예측 · 제미나이 · 뮤즈 각 5세트입니다.', style: TextStyle(fontSize: 11, color: Colors.grey.shade700, height: 1.4)),
      const SizedBox(height: 6),
      for (final (key, name, c) in kBuyGroups)
        () {
          final mine = picks.where((p) => p.$1.split(':')[1] == key).toList();
          return Container(
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: c.withValues(alpha: 0.35))),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('$name · ${n[key]}세트 · ${buyWon(n[key]!)}', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900, color: c)),
              if (mine.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(_wait[key] ?? '월요일 공개 뒤 서버가 등록합니다', style: TextStyle(fontSize: 12, color: Colors.orange.shade900)),
                ),
              for (final p in mine) ...[
                // 제미나이 앞 2세트는 일반 사용자(복권재미 '복권명당 추천번호')에게도 나감 — research_public_worker.GEMINI_SETS
                if (key == 'hypothesis' && int.parse(p.$1.split(':')[2]) < kPublicGeminiSets)
                  Padding(
                    padding: const EdgeInsets.only(top: 6, left: 30),
                    child: Container(
                      key: ValueKey('public_tag_${p.$1}'),
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                      decoration: BoxDecoration(color: const Color(0xFF1565C0), borderRadius: BorderRadius.circular(6)),
                      child: const Text('일반제공', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, color: Colors.white)),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: BriefingSetMarks(id: p.$1, numbers: p.$3, child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [for (final v in p.$3) lottoBall(v, size: 28)],
                  )),
                ),
              ],
            ]),
          );
        }(),
    ]);
  }
}
