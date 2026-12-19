// 프라임 탭 (2026-12-20 사용자 지시) — 복권재미 오른쪽. 구독한 사람만 보인다(primeNotifier · 지금은 관리자 미리 보기).
//   대시보드: 이번 주 추천번호 세트(본 브리핑과 같은 몫) + 제미나이 가설 명당(가설 문장 포함). 앱은 저장본만 읽는다.
//   shortcut: 연구 표(research_results · research_predictions)를 바로 읽음, 구독자에게 열기 전에 공개 전용 표로 옮길 것
import 'package:flutter/material.dart';

import '../services/research/ai_dept_status.dart';
import '../services/research/briefing_hit_check.dart';
import '../widgets/briefing_buy_card.dart';
import '../widgets/hypothesis_track_card.dart' show HypothesisTrackStores;

class PrimeScreen extends StatefulWidget {
  const PrimeScreen({super.key});
  @override
  State<PrimeScreen> createState() => _PrimeScreenState();
}

class _PrimeScreenState extends State<PrimeScreen> {
  late int _target;
  late Future<(List<HitRound>, Map<String, dynamic>?)> _f;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _target = AiDeptStatus.targetRound(DateTime.now());
    _f = _fetch(_target);
  }

  static Future<(List<HitRound>, Map<String, dynamic>?)> _fetch(int target) async =>
      (await BriefingHitCheck.load(), await loadBriefingAlloc(target));

  Widget _section(String title, IconData icon, Color c, Widget child) => Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: c.withValues(alpha: 0.35))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(icon, color: c, size: 20),
            const SizedBox(width: 6),
            Text(title, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900, color: c)),
          ]),
          const SizedBox(height: 8),
          child,
        ]),
      );

  @override
  Widget build(BuildContext context) => RefreshIndicator(
        onRefresh: () async => setState(_load),
        child: ListView(padding: const EdgeInsets.all(16), children: [
          Container(
            key: const ValueKey('prime_header'),
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: const LinearGradient(colors: [Color(0xFF4A148C), Color(0xFFB8860B)]),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(children: [
              const Icon(Icons.workspace_premium_rounded, color: Colors.white, size: 34),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('프라임 대시보드', style: TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.w900)),
                  Text('$_target회 · 추천번호 세트 · 가설 명당', style: const TextStyle(color: Colors.white70, fontSize: 12.5)),
                ]),
              ),
            ]),
          ),
          _section('이번 주 추천번호', Icons.confirmation_number_rounded, const Color(0xFFD84315),
              FutureBuilder<(List<HitRound>, Map<String, dynamic>?)>(
                future: _f,
                builder: (context, snap) {
                  if (snap.connectionState != ConnectionState.done) {
                    return const Padding(padding: EdgeInsets.all(12), child: Center(child: CircularProgressIndicator(strokeWidth: 2)));
                  }
                  if (snap.hasError || snap.data == null) {
                    return Text('번호를 불러오지 못했습니다. 아래로 당겨 다시 시도하세요.', style: TextStyle(fontSize: 12.5, color: Colors.orange.shade900));
                  }
                  return BriefingBuyCard(target: _target, rounds: snap.data!.$1, alloc: snap.data!.$2);
                },
              )),
          _section('가설 명당', Icons.storefront_rounded, const Color(0xFF6A1B9A),
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                HypothesisTrackStores(key: ValueKey('prime_hyp_$_target'), target: _target),
                Text('이번 주 가설이 아직 없으면 비어 보입니다(가설은 회차마다 새로 정해집니다).',
                    style: TextStyle(fontSize: 10.5, color: Colors.grey.shade600)),
              ])),
          Text('모든 조합의 1등 확률은 같습니다(1/8,145,060). 추천번호와 가설 명당은 당첨을 보장하지 않습니다.',
              style: TextStyle(fontSize: 10.5, color: Colors.grey.shade700)),
        ]),
      );
}
