// 본 브리핑 '이번 회차 번호' (2026-12-16 사용자 지시) — 비인기 · 삼안엔진 · 제미나이. 1만 원(10세트)에서 성적이 좋으면 1만 5천 원(15세트)까지.
//   몫은 서버(research_council.py allocation)가 회차마다 정해 저장한다 — 앱은 그 몫대로 등록본의 앞에서부터 보여 주기만 한다.
//   삼안엔진은 서버가 몫만큼만 번호를 만든다.
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../services/research/briefing_hit_check.dart';
import 'briefing_set_marks.dart';
import 'budget_pick_card.dart';
import 'purchase_recommend_card.dart' show lottoBall;

/// (묶음 key, 이름, 색) — 보여 주는 순서
const kBuyGroups = [
  ('popularity', '비인기', Color(0xFF6A1B9A)),
  ('council_muse', '삼안 · 뮤즈', Color(0xFF283593)),
  ('council_gpt', '삼안 · 지피티', Color(0xFF283593)),
  ('council_claude', '삼안 · 클로드', Color(0xFF283593)),
  ('hypothesis', '제미나이 추천번호', Color(0xFF4527A0)),
  // 반대로세트 (2026-12-16) — 위 세트들의 공유 번호 1~2개 + 아무도 안 쓴 번호. 서버 몫(10~15세트) 밖의 추가 5세트
  ('reverse', '반대로', Color(0xFF00695C)),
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

/// 묶음별 세트 수 (순수 함수) — 몫이 아직 없으면 기본 15세트(비인기 4 · 뮤즈 5 · 지피티 1 · 클로드 1 · 제미나이 1 · 반대로 3)
Map<String, int> buyCounts(Map<String, dynamic>? alloc) {
  final c = Map<String, dynamic>.from(alloc?['council'] as Map? ?? const {});
  return {
    'popularity': (alloc?['popularity'] as num?)?.toInt() ?? 4,
    for (final k in ['council_muse', 'council_gpt', 'council_claude']) k: (c[k] as num?)?.toInt() ?? (k == 'council_muse' ? 5 : 1),
    'hypothesis': (alloc?['hypothesis'] as num?)?.toInt() ?? 1,
    'reverse': (alloc?['reverse'] as num?)?.toInt() ?? 3,
  };
}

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

  static const _wait = {'popularity': '수요일 0시에 나옵니다', 'hypothesis': '화요일 17시에 제미나이가 뽑습니다', 'reverse': '수요일 비인기가 나온 뒤에 만듭니다'};

  @override
  Widget build(BuildContext context) {
    final n = buyCounts(alloc);
    final picks = buyPicks(rounds, target, alloc);
    final total = n.values.fold(0, (a, b) => a + b);
    final reasons = [for (final x in (alloc?['reasons'] as List? ?? const [])) '$x'];
    return Column(key: const ValueKey('briefing_buy'), crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('이번 주 추천번호 ${buyWon(total)} ($total세트)',
          key: const ValueKey('buy_total'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: Color(0xFFBF360C))),
      Text('뮤즈는 늘 5세트, 나머지는 최근 성적이 우연을 넘는 쪽에 세트를 더합니다.', style: TextStyle(fontSize: 11, color: Colors.grey.shade700, height: 1.4)),
      for (final x in reasons) Text('· $x', style: TextStyle(fontSize: 11, color: Colors.grey.shade700, height: 1.4)),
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
              if (key == 'reverse')
                Text('위 세 묶음(비인기 · 삼안 · 제미나이) 모두에 나온 번호 1~2개 + 아무도 안 쓴 번호. 맞힐 확률이 높은 게 아니라 비워 둔 번호를 덮습니다.',
                    style: TextStyle(fontSize: 11, color: Colors.grey.shade700, height: 1.4)),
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
