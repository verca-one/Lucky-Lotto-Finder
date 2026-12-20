// 복권재미 파란 상자 아래 '복권명당 추천번호' 2세트 (2026-12-20 사용자 지시 — 사용자에게는 '제미나이'가 아니라 복권명당 추천번호)
//   본 브리핑의 제미나이(7183) 등록본 앞 2세트 — 공개 전용 표(research_public_gemini)만 읽는다. 쓰기는 서버 research_public_worker.py.
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'purchase_recommend_card.dart' show lottoBall;

/// (회차, 세트들) — 없으면 null
typedef PublicGemini = (int, List<List<int>>);

Future<PublicGemini?> loadPublicGemini() async {
  final rows = await Supabase.instance.client
      .from('research_public_gemini')
      .select('target_round,sets')
      .order('target_round', ascending: false)
      .limit(1);
  if ((rows as List).isEmpty) return null;
  final r = rows.first;
  return (
    (r['target_round'] as num).toInt(),
    [for (final s in (r['sets'] as List)) [for (final n in (s as List)) (n as num).toInt()]],
  );
}

class PublicGeminiCard extends StatefulWidget {
  final Future<PublicGemini?> Function()? loader; // 테스트용 주입
  const PublicGeminiCard({super.key, this.loader});
  @override
  State<PublicGeminiCard> createState() => _PublicGeminiCardState();
}

class _PublicGeminiCardState extends State<PublicGeminiCard> {
  static const _c = Color(0xFF1565C0);
  late final Future<PublicGemini?> _f = (widget.loader ?? loadPublicGemini)().catchError((_) => null);

  /// 한 주 진행표 — 화요일에 추천번호가 나오고 토요일에 추첨
  static const _week = [('일', ''), ('월', ''), ('화', '추천'), ('수', ''), ('목', ''), ('금', ''), ('토', '추첨')];

  Widget _schedule() {
    final today = DateTime.now().toUtc().add(const Duration(hours: 9)).weekday % 7; // 일=0 (한국 시간)
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        for (final (i, (d, tag)) in _week.indexed)
          Expanded(
            child: Container(
              key: ValueKey('week_$d'),
              margin: const EdgeInsets.symmetric(horizontal: 2),
              padding: const EdgeInsets.symmetric(vertical: 5),
              decoration: BoxDecoration(
                color: tag == '추천' ? _c : (tag == '추첨' ? const Color(0xFFE65100) : Colors.grey.shade100),
                borderRadius: BorderRadius.circular(8),
                border: i == today ? Border.all(color: Colors.black87, width: 2) : null,
              ),
              child: Column(children: [
                Text(d, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: tag.isEmpty ? Colors.grey.shade700 : Colors.white)),
                Text(tag.isEmpty ? (i == today ? '오늘' : ' ') : tag,
                    style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: tag.isEmpty ? Colors.grey.shade700 : Colors.white)),
              ]),
            ),
          ),
      ]),
      const SizedBox(height: 4),
      Text('추천번호 — 화요일에 추천됩니다 · 토요일 저녁 추첨', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Colors.grey.shade800)),
    ]);
  }

  @override
  Widget build(BuildContext context) => Container(
        key: const ValueKey('public_gemini_card'),
        width: double.infinity,
        margin: const EdgeInsets.fromLTRB(16, 14, 16, 4),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: _c.withValues(alpha: 0.3)),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 8, offset: const Offset(0, 2))],
        ),
        child: FutureBuilder<PublicGemini?>(
          future: _f,
          builder: (context, snap) {
            final d = snap.data;
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Icon(Icons.auto_awesome_rounded, color: _c, size: 20),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(d == null ? '복권명당 추천번호' : '복권명당 추천번호 — ${d.$1}회',
                      style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900, color: _c)),
                ),
              ]),
              const SizedBox(height: 8),
              if (snap.connectionState != ConnectionState.done)
                const Center(child: Padding(padding: EdgeInsets.all(8), child: CircularProgressIndicator(strokeWidth: 2)))
              else if (d == null || d.$2.isEmpty)
                Text('이번 주 번호는 화요일 저녁에 나옵니다.', style: TextStyle(fontSize: 12.5, color: Colors.grey.shade700))
              else
                for (final s in d.$2)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [for (final v in s) lottoBall(v, size: 34)]),
                  ),
              Container(
                key: const ValueKey('no_guarantee'),
                width: double.infinity,
                margin: const EdgeInsets.only(top: 2, bottom: 10),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                decoration: BoxDecoration(color: const Color(0xFFFFF3E0), borderRadius: BorderRadius.circular(8)),
                child: const Text('※ 추천번호는 당첨을 보장하지 않습니다. 모든 조합의 1등 확률은 같습니다(1/8,145,060).',
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFFBF360C))),
              ),
              _schedule(),
            ]);
          },
        ),
      );
}
