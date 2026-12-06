// 엔진 브리핑 상자 — 지난 회차 추천번호 당첨확인 금액 (토 추첨 뒤 ~ 일요일 23:00 KST 까지만, 2026-11-30 사용자 지시)
//   예전 관리자 메뉴 '브리핑 추천 당첨확인'을 대신한다. 산 번호(④ 제미나이 · ② 비인기 10세트)와 전체 20세트 금액을 나란히.
import 'package:flutter/material.dart';

import '../services/research/briefing_hit_check.dart';

const kBoughtGroups = {'hypothesis', 'popularity', 'no_overlap'}; // 사는 번호 (master_briefing_section '이번 회차 번호' — 2026-12-06 안겹침 포함)

String _won(int v) => v.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');

/// 보여줄 줄 (순수 함수) — 추첨된 가장 최근 회차가 아니거나 일요일 23:00 KST 가 지나면 null
(String, bool)? lastRoundPrizeText(List<HitRound> rounds, DateTime now) {
  final r = rounds.where((x) => x.drawn).firstOrNull;
  if (r == null) return null;
  final d = DateTime.tryParse(r.drawDate);
  if (d == null) return null;
  final until = DateTime.utc(d.year, d.month, d.day + 1, 23 - 9); // 다음 날(일) 23:00 KST
  if (!now.toUtc().isBefore(until)) return null;
  (int, int, bool) sum(Iterable<HitGroup> gs) {
    var won = 0, sets = 0, known = true;
    for (final g in gs) {
      sets += g.sets.length;
      for (final s in g.won) {
        final a = r.amountOf(s.rank!);
        if (a == null) {
          known = false;
        } else {
          won += a;
        }
      }
    }
    return (won, sets, known);
  }

  final all = sum(r.groups);
  final bought = sum(r.groups.where((g) => kBoughtGroups.contains(g.def.key)));
  String part((int, int, bool) x) => x.$1 == 0 && x.$3 ? '낙첨' : '${_won(x.$1)}원${x.$3 ? '' : '+'}';
  final ranks = (r.rankCounts.entries.toList()..sort((a, b) => a.key.compareTo(b.key)))
      .map((e) => '${e.key}등 ${e.value}장').join(' · ');
  return ('${r.round}회 당첨확인 — 산 번호 ${bought.$2}세트 ${part(bought)} · 전체 ${all.$2}세트 ${part(all)}'
      '${ranks.isEmpty ? '' : ' ($ranks)'}', ranks.isNotEmpty);
}

class LastRoundPrizeLine extends StatefulWidget {
  final Future<List<HitRound>> Function()? loader;
  final DateTime Function()? clock;
  const LastRoundPrizeLine({super.key, this.loader, this.clock});
  @override
  State<LastRoundPrizeLine> createState() => _LastRoundPrizeLineState();
}

class _LastRoundPrizeLineState extends State<LastRoundPrizeLine> {
  (String, bool)? _text;

  @override
  void initState() {
    super.initState();
    (widget.loader ?? BriefingHitCheck.load)().then((rs) {
      if (mounted) setState(() => _text = lastRoundPrizeText(rs, (widget.clock ?? DateTime.now)()));
    }).catchError((_) {}); // 못 읽으면 줄을 숨김
  }

  @override
  Widget build(BuildContext context) {
    final t = _text;
    if (t == null) return const SizedBox.shrink();
    final win = t.$2;
    return Container(
      key: const ValueKey('last_round_prize'),
      width: double.infinity,
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: win ? const Color(0xFFFFF8E1) : Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: win ? const Color(0xFFFFD54F) : const Color(0xFFD1C4E9)),
      ),
      child: Text('${win ? '🎉 ' : ''}${t.$1}',
          style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: Color(0xFF4527A0), height: 1.35)),
    );
  }
}
