// 엔진 브리핑 상자 — 지난 회차 추천번호 당첨확인 금액 (토 추첨 뒤 ~ 일요일 23:00 KST 까지만, 2026-11-30 사용자 지시)
//   예전 관리자 메뉴 '브리핑 추천 당첨확인'을 대신한다. 산 번호(본 브리핑에서 체크한 세트만 — 2026-12-14)와 전체 금액을 나란히.
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/research/briefing_hit_check.dart';
import 'briefing_set_marks.dart' show kBriefingCheckedKey;

String _won(int v) => v.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');

/// 보여줄 줄 (순수 함수) — 추첨된 가장 최근 회차가 아니거나 일요일 23:00 KST 가 지나면 null
///   [checked] = 본 브리핑에서 체크한 세트 id ('회차:영역:순번')
(String, bool)? lastRoundPrizeText(List<HitRound> rounds, DateTime now, {Set<String> checked = const {}}) {
  final r = rounds.where((x) => x.drawn).firstOrNull;
  if (r == null) return null;
  final d = DateTime.tryParse(r.drawDate);
  if (d == null) return null;
  final until = DateTime.utc(d.year, d.month, d.day + 1, 23 - 9); // 다음 날(일) 23:00 KST
  if (!now.toUtc().isBefore(until)) return null;
  (int, int, bool) sum(Iterable<HitGroup> gs, {bool onlyChecked = false}) {
    var won = 0, sets = 0, known = true;
    for (final g in gs) {
      for (final (i, s) in g.sets.indexed) {
        if (onlyChecked && !checked.contains('${r.round}:${g.def.key}:$i')) continue;
        sets++;
        if (s.rank == null) continue;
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
  final bought = sum(r.groups, onlyChecked: true);
  String part((int, int, bool) x) => x.$1 == 0 && x.$3 ? '낙첨' : '${_won(x.$1)}원${x.$3 ? '' : '+'}';
  final ranks = (r.rankCounts.entries.toList()..sort((a, b) => a.key.compareTo(b.key)))
      .map((e) => '${e.key}등 ${e.value}장').join(' · ');
  return ('${r.round}회 당첨확인 — ${bought.$2 == 0 ? '산 번호 체크 없음' : '산 번호 ${bought.$2}세트 ${part(bought)}'} · 전체 ${all.$2}세트 ${part(all)}'
      '${ranks.isEmpty ? '' : ' ($ranks)'}', ranks.isNotEmpty);
}

class LastRoundPrizeLine extends StatefulWidget {
  final Future<List<HitRound>> Function()? loader;
  final DateTime Function()? clock;
  final VoidCallback? onTap; // 누르면 세트별 채점 화면
  const LastRoundPrizeLine({super.key, this.loader, this.clock, this.onTap});
  @override
  State<LastRoundPrizeLine> createState() => _LastRoundPrizeLineState();
}

class _LastRoundPrizeLineState extends State<LastRoundPrizeLine> {
  (String, bool)? _text;

  @override
  void initState() {
    super.initState();
    (widget.loader ?? BriefingHitCheck.load)().then((rs) async {
      final checked = {...(await SharedPreferences.getInstance()).getStringList(kBriefingCheckedKey) ?? const <String>[]};
      if (mounted) setState(() => _text = lastRoundPrizeText(rs, (widget.clock ?? DateTime.now)(), checked: checked));
    }).catchError((_) {}); // 못 읽으면 줄을 숨김
  }

  @override
  Widget build(BuildContext context) {
    final t = _text;
    if (t == null) return const SizedBox.shrink();
    final win = t.$2;
    return GestureDetector(
      onTap: widget.onTap,
      child: Container(
      key: const ValueKey('last_round_prize'),
      width: double.infinity,
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: win ? const Color(0xFFFFF8E1) : Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: win ? const Color(0xFFFFD54F) : const Color(0xFFD1C4E9)),
      ),
      child: Text('${win ? '🎉 ' : ''}${t.$1}${widget.onTap == null ? '' : '  ›'}',
          style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: Color(0xFF4527A0), height: 1.35)),
    ));
  }
}
