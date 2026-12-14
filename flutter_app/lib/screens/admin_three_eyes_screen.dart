// 삼안엔진 (2026-12-15 사용자 지시) — AI 회의(lotto_council)에서 각 AI 가 낸 관점을 그대로 고정한 세 엔진: 지피티 · 뮤즈 · 클로드
//   서버(research_council.py)가 매주 사전 등록한 번호와 추첨 뒤 성적만 읽는다. 앱은 계산 · 저장하지 않는다.
import 'package:flutter/material.dart';

import '../services/research/briefing_hit_check.dart';
import '../widgets/purchase_recommend_card.dart' show lottoBall;

/// (당첨 확인 묶음 key, 이름, 관점, 회의 때 되짚기 성적, 색)
const kThreeEyes = [
  ('council_gpt', '지피티 엔진', '생존분석 — 번호마다 쉰 기간을 보고, 과거에 같은 기간을 쉰 번호가 바로 다음 회차에 나온 비율로 점수를 매겨 30개 번호를 겹치지 않게 나눕니다.',
      '되짚기: 301~1254회 세트당 0.810개 · 51~300회 0.795개 (우연 0.800)', Color(0xFF00897B)),
  ('council_muse', '뮤즈 엔진', '보너스 역전 — 보너스로 자주 뽑혔지만 본번호로는 덜 나온 번호가 넘어온다고 봅니다. 직전 보너스와 자주 같이 나온 번호는 깎고, 상위 3개를 고정수로 씁니다.',
      '되짚기: 301~1254회 세트당 0.853개 · 51~300회 0.847개 (우연 0.800)', Color(0xFF6A1B9A)),
  ('council_claude', '클로드 엔진', '끝수 흐름 + 궁합 — 최근 10회에 자주 나온 끝수의 번호를 씨앗으로 잡고, 그 번호와 역대 가장 자주 같이 나온 번호들로 채웁니다.',
      '되짚기: 301~1254회 세트당 0.794개 · 51~300회 0.790개 (우연 0.800)', Color(0xFFD84315)),
];

/// 엔진 하나의 실전 성적 (순수 함수) — 추첨이 끝난 회차만: (회차 수, 세트 수, 맞은 개수 합, 3개 이상 세트 수)
(int, int, int, int) engineRecord(List<HitRound> rounds, String key) {
  var r = 0, s = 0, m = 0, w = 0;
  for (final x in rounds.where((x) => x.drawn)) {
    final g = x.groups.where((g) => g.def.key == key && g.registered).firstOrNull;
    if (g == null) continue;
    r++;
    s += g.sets.length;
    m += g.sets.fold(0, (a, e) => a + e.hits.length);
    w += g.won.length;
  }
  return (r, s, m, w);
}

class AdminThreeEyesScreen extends StatefulWidget {
  final Future<List<HitRound>> Function()? loader;
  const AdminThreeEyesScreen({super.key, this.loader});
  @override
  State<AdminThreeEyesScreen> createState() => _AdminThreeEyesScreenState();
}

class _AdminThreeEyesScreenState extends State<AdminThreeEyesScreen> {
  late Future<List<HitRound>> _f = (widget.loader ?? BriefingHitCheck.load)();

  Widget _engine(List<HitRound> rounds, (String, String, String, String, Color) e) {
    final (key, name, view, back, c) = e;
    HitGroup? of(HitRound x) => x.groups.where((g) => g.def.key == key && g.registered).firstOrNull;
    final next = rounds.where((x) => !x.drawn && of(x) != null).firstOrNull;
    final last = rounds.where((x) => x.drawn && of(x) != null).firstOrNull;
    final rec = engineRecord(rounds, key);
    return Card(
      key: ValueKey('eye_$key'),
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: c.withValues(alpha: 0.35))),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(name, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: c)),
          const SizedBox(height: 4),
          Text(view, style: TextStyle(fontSize: 12, color: Colors.grey.shade800, height: 1.45)),
          const SizedBox(height: 10),
          Text(next == null ? '이번 회차 번호 — 아직 등록 전 (월요일 공개 뒤 서버가 등록)' : '${next.round}회 번호',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
          if (next != null)
            for (final s in of(next)!.sets)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [for (final n in s.numbers) lottoBall(n, size: 30)]),
              ),
          const SizedBox(height: 10),
          Text(
              rec.$1 == 0
                  ? '실전 성적 — 아직 없음 (1255회부터 매주 쌓입니다)'
                  : '실전 성적 — ${rec.$1}회차 · ${rec.$2}세트 · 세트당 ${(rec.$3 / rec.$2).toStringAsFixed(2)}개 (우연 0.80) · 3개 이상 ${rec.$4}세트',
              key: ValueKey('eye_record_$key'),
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800)),
          if (last != null)
            Text('지난 ${last.round}회: ${[for (final s in of(last)!.sets) '${s.hits.length}개${s.rank == null ? '' : '(${s.rank}등)'}'].join(' · ')}',
                style: TextStyle(fontSize: 12, color: Colors.grey.shade800)),
          const SizedBox(height: 4),
          Text(back, style: TextStyle(fontSize: 11, color: Colors.grey.shade600)),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('삼안엔진', style: TextStyle(fontWeight: FontWeight.w800)),
          backgroundColor: const Color(0xFF283593),
          foregroundColor: Colors.white,
          actions: [IconButton(icon: const Icon(Icons.refresh), onPressed: () => setState(() => _f = (widget.loader ?? BriefingHitCheck.load)()))],
        ),
        body: FutureBuilder<List<HitRound>>(
          future: _f,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
            final rounds = snap.data ?? const <HitRound>[];
            return ListView(padding: const EdgeInsets.all(14), children: [
              Text('세 AI 가 회의에서 낸 관점을 그대로 고정한 엔진입니다. 매주 월요일 공개 뒤 번호를 사전 등록하고, 추첨 뒤 실제 번호로 판정합니다.',
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade700, height: 1.45)),
              const SizedBox(height: 10),
              for (final e in kThreeEyes) _engine(rounds, e),
              Text('되짚기 성적은 과거 회차에 대어 본 값이고, 진짜 판정은 실전 성적입니다. 1 · 2등 확률은 어떤 세트든 같습니다.',
                  style: TextStyle(fontSize: 11, color: Colors.grey.shade600, height: 1.4)),
            ]);
          },
        ),
      );
}
