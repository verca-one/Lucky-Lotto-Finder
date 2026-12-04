// 본 브리핑 ⑤ 안겹침 추천번호 (no-1.1 · 없으면 no-1.0) — 서버(research_no_overlap.py)가 저장한 것만 읽는다. 앱은 계산·저장하지 않는다.
//   서로 번호가 안 겹치는 5세트(30개 번호). no-1.1 은 ④ 제미나이 · ② 비인기가 덜 쓴 번호로 채워 15세트 한 판의 당첨되는 주를 늘린다.
//   1등 · 2등 확률은 어떤 세트든 같다.
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../services/research/number_popularity.dart' show PopularityScore;
import 'briefing_set_marks.dart';
import 'master_briefing_section.dart' show PopularityTag;
import 'purchase_recommend_card.dart' show lottoBall, statusChip;

const kNoOverlapColor = Color(0xFF00695C);

/// 저장본 payload (없으면 null) — research_results(no_overlap), 직전 회차까지 반영된 것 중 가장 새 버전
Future<Map<String, dynamic>?> loadNoOverlap(int target) async {
  final rows = await Supabase.instance.client.from('research_results').select('payload')
      .eq('research_type', 'no_overlap')
      .eq('target_round', target).eq('training_end_round', target - 1).order('model_version', ascending: false).limit(1);
  final l = List<Map<String, dynamic>>.from(rows as List);
  return l.isEmpty ? null : Map<String, dynamic>.from(l.first['payload'] as Map);
}

class NoOverlapCard extends StatefulWidget {
  final int target;
  final bool released; // 월요일 공개 전이면 번호를 안 보임
  final Future<Map<String, dynamic>?> Function(int target)? loader;
  const NoOverlapCard({super.key, required this.target, this.released = true, this.loader});
  @override
  State<NoOverlapCard> createState() => _NoOverlapCardState();
}

class _NoOverlapCardState extends State<NoOverlapCard> {
  late final Future<Map<String, dynamic>?> _f = (widget.loader ?? loadNoOverlap)(widget.target).catchError((_) => null);

  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String, dynamic>?>(
        future: _f,
        builder: (context, snap) {
          final p = snap.data;
          final picks = [
            for (final e in (p?['picks'] as List? ?? const [])) PopularityScore.fromJson(Map<String, dynamic>.from(e as Map)),
          ];
          final status = switch ('${p?['picks_status']}') {
            'registered' => ('사전 등록 완료', Colors.teal.shade700),
            'pending' => ('등록 대기', Colors.grey.shade700),
            _ => ('저장본 없음', Colors.grey.shade700),
          };
          final covered = (p?['covered'] as num?)?.toInt();
          final fills = [for (final f in (p?['fills'] as List? ?? const [])) '$f'];
          final all = (p?['covered_all'] as num?)?.toInt();
          return Container(
            key: const ValueKey('no_overlap_card'),
            width: double.infinity,
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFB2DFDB))),
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Container(
                  width: 22, height: 22, alignment: Alignment.center,
                  decoration: BoxDecoration(color: kNoOverlapColor, borderRadius: BorderRadius.circular(6)),
                  child: const Text('5', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w900)),
                ),
                const SizedBox(width: 8),
                Expanded(child: Text('${widget.target}회 안겹침 추천번호',
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: kNoOverlapColor))),
                statusChip(status.$1, status.$2),
              ]),
              const SizedBox(height: 4),
              Text(
                  fills.isEmpty
                      ? '5세트끼리 같은 번호 없음${covered == null ? '' : ' (번호 $covered개 사용)'} · 다른 사람이 덜 고르는 조합부터'
                      : '5세트끼리 같은 번호 없음${covered == null ? '' : ' (번호 $covered개 사용)'} · ${fills.join(' · ')}가 덜 쓴 번호로 채움'
                          '${all == null ? '' : ' — 15세트가 45개 중 $all개 번호 사용'}',
                  key: const ValueKey('no_overlap_sub'),
                  style: TextStyle(fontSize: 11, color: Colors.grey.shade600, height: 1.4)),
              const SizedBox(height: 8),
              if (!widget.released)
                Text('${widget.target}회 번호는 ④ · ②가 나온 뒤 수요일 0시 이후에 나옵니다.', style: TextStyle(fontSize: 12, color: Colors.grey.shade700))
              else if (snap.connectionState != ConnectionState.done)
                const Padding(padding: EdgeInsets.all(8), child: Center(child: CircularProgressIndicator(strokeWidth: 2)))
              else if (picks.isEmpty)
                Text('아직 없음 — ④ 제미나이 · ② 비인기가 나온 뒤(수요일 0시 이후) 서버가 만듭니다', style: TextStyle(fontSize: 12, color: Colors.orange.shade900))
              else
                for (final (i, s) in picks.indexed)
                  Container(
                    margin: const EdgeInsets.only(bottom: 6),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                    decoration: BoxDecoration(color: kNoOverlapColor.withValues(alpha: 0.06), borderRadius: BorderRadius.circular(10)),
                    child: Column(children: [
                      BriefingSetMarks(id: '${widget.target}:no_overlap:$i', numbers: s.set, child: Row(children: [
                        SizedBox(width: 18, child: Text('${i + 1}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: kNoOverlapColor))),
                        Expanded(
                          child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [for (final n in s.set) lottoBall(n, size: 28)]),
                        ),
                      ])),
                      const SizedBox(height: 4),
                      Align(alignment: Alignment.centerRight, child: PopularityTag(score: s)),
                    ]),
                  ),
              Text(
                  '내 알고리즘(lotto-algorithm) 후보 3만 개에서 고릅니다. 1등 · 2등 확률은 어떤 세트든 같고, 이 구성은 '
                  '${fills.isEmpty ? '5세트' : '④ · ②와 함께 사는 15세트'} 중 한 장이라도 5등 이상인 주를 늘리려는 것입니다'
                  '${fills.isEmpty ? '(약 11.9%, 따로 뽑으면 11.4%)' : '(1253회 구성으로 계산하면 29.7% → 31.5%)'}. '
                  '되짚기에서 번호를 맞히는 힘은 우연과 같았습니다.',
                  style: TextStyle(fontSize: 10.5, color: Colors.grey.shade700, height: 1.4)),
            ]),
          );
        },
      );
}
