// 본 브리핑 — 구매 금액을 넣으면 그 금액만큼(1,000원 = 1세트) 이번 회차 번호에서 골라 줌 (2026-12-14 사용자 지시)
//   고르는 순서: 아직 안 쓴 번호를 가장 많이 더하는 세트부터 (한 장이라도 5등 이상인 주를 늘리는 쪽), 같으면 비인기 → 제미나이 → 안겹침.
//   [이대로 체크]를 누르면 그 세트들만 체크(= 산 번호)로 표시한다. 앱은 계산 · 서버 저장을 하지 않는다 (폰 안 체크만).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'briefing_set_marks.dart' show kBriefingCheckedKey;

/// (체크 id, 이름, 번호 6개)
typedef BudgetSet = (String, String, List<int>);

/// 금액에 맞춰 n세트 고르기 (순수 함수) — 새 번호를 가장 많이 더하는 세트부터, 같으면 pool 순서
List<BudgetSet> budgetPick(List<BudgetSet> pool, int n) {
  final rest = [...pool], used = <int>{}, out = <BudgetSet>[];
  while (out.length < n && rest.isNotEmpty) {
    var best = 0, gain = -1;
    for (final (i, s) in rest.indexed) {
      final g = s.$3.where((v) => !used.contains(v)).length;
      if (g > gain) (best, gain) = (i, g);
    }
    final s = rest.removeAt(best);
    used.addAll(s.$3);
    out.add(s);
  }
  return out;
}

class BudgetPickCard extends StatefulWidget {
  final int target;
  final Future<List<BudgetSet>> Function() loader; // 이번 회차 번호 전체 (비인기 → 제미나이 → 안겹침 순)
  final VoidCallback? onApplied; // 체크를 바꾼 뒤 (화면 다시 그리기)
  const BudgetPickCard({super.key, required this.target, required this.loader, this.onApplied});
  @override
  State<BudgetPickCard> createState() => _BudgetPickCardState();
}

class _BudgetPickCardState extends State<BudgetPickCard> {
  static const _c = Color(0xFFD84315);
  List<BudgetSet> _pool = const [];
  int _n = 0;

  @override
  void initState() {
    super.initState();
    widget.loader().then((p) {
      if (mounted) setState(() => _pool = p);
    }).catchError((_) {});
  }

  Future<void> _apply(List<BudgetSet> picks) async {
    final prefs = await SharedPreferences.getInstance();
    final keep = (prefs.getStringList(kBriefingCheckedKey) ?? const <String>[]).where((id) => !id.startsWith('${widget.target}:'));
    await prefs.setStringList(kBriefingCheckedKey, [...keep, for (final p in picks) p.$1]);
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text('${picks.length}세트를 산 번호로 체크했습니다')));
    widget.onApplied?.call();
  }

  @override
  Widget build(BuildContext context) {
    final picks = budgetPick(_pool, _n);
    return Container(
      key: const ValueKey('budget_pick_card'),
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: _c.withValues(alpha: 0.3))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('구매 금액으로 고르기', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900, color: _c)),
        const SizedBox(height: 6),
        TextField(
          key: const ValueKey('budget_input'),
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: InputDecoration(
            isDense: true, border: const OutlineInputBorder(), suffixText: '원',
            hintText: '예: 5000 (1,000원 = 1세트 · 지금 ${_pool.length}세트까지)',
          ),
          onChanged: (t) => setState(() => _n = (int.tryParse(t) ?? 0) ~/ 1000),
        ),
        if (_n > 0 && _pool.isEmpty)
          Padding(padding: const EdgeInsets.only(top: 6), child: Text('아직 나온 번호가 없습니다 (제미나이 화 17시 · 비인기 수 0시).', style: TextStyle(fontSize: 12, color: Colors.grey.shade700))),
        if (picks.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text('${picks.length}세트 · ${picks.length * 1000}원 — 번호 ${{for (final p in picks) ...p.$3}.length}개를 덮음'
              '${_n > _pool.length ? ' (나온 번호가 ${_pool.length}세트뿐)' : ''}',
              key: const ValueKey('budget_summary'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
          for (final p in picks)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text('${p.$2} — ${p.$3.join(' · ')}', style: TextStyle(fontSize: 12.5, color: Colors.grey.shade900)),
            ),
          const SizedBox(height: 6),
          FilledButton(
            key: const ValueKey('budget_apply'),
            style: FilledButton.styleFrom(backgroundColor: _c, visualDensity: VisualDensity.compact),
            onPressed: () => _apply(picks),
            child: const Text('이대로 체크 (산 번호로 표시)', style: TextStyle(fontWeight: FontWeight.w800)),
          ),
          Text('겹치는 번호가 적은 세트부터 골라, 한 장이라도 5등 이상 나올 확률이 높아지게 합니다. 1 · 2등 확률은 어떤 세트든 같습니다.',
              style: TextStyle(fontSize: 10.5, color: Colors.grey.shade600, height: 1.4)),
        ],
      ]),
    );
  }
}
