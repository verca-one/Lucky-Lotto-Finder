// 복권재미 파란 상자 아래 '제미나이 추천번호' 2세트 (2026-12-20 사용자 지시)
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
                  child: Text(d == null ? '제미나이 추천번호' : '제미나이 추천번호 — ${d.$1}회',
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
              Text('모든 조합의 1등 확률은 같습니다(1/8,145,060). 재미로 참고하세요.',
                  style: TextStyle(fontSize: 10.5, color: Colors.grey.shade600)),
            ]);
          },
        ),
      );
}
