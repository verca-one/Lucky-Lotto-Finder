// 본 브리핑 — 구매 금액을 넣으면 그 금액만큼(1,000원 = 1세트) 이번 회차 번호에서 골라 줌 (2026-12-14 사용자 지시)
//   고르는 순서: 아직 안 쓴 번호를 가장 많이 더하는 세트부터 (한 장이라도 5등 이상인 주를 늘리는 쪽), 같으면 비인기 → 제미나이 → 안겹침.
//   고른 세트를 아래 묶음 목록과 같은 모양(체크상자 · 번호 공 · ★)으로 보여 주고, 체크는 사용자가 하나씩 한다 (2026-12-16 사용자 지시 — 한꺼번에 '산 번호로 표시'하지 않음).
//   체크 = 산 번호 (폰 안에만 저장 · 아래 묶음 목록의 체크와 같은 값). 앱은 계산 · 서버 저장을 하지 않는다.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'briefing_set_marks.dart';
import 'purchase_recommend_card.dart' show lottoBall;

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
  const BudgetPickCard({super.key, required this.target, required this.loader});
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
          for (final p in picks) ...[
            Padding(padding: const EdgeInsets.only(top: 6, left: 32), child: Text(p.$2, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: Colors.grey.shade800))),
            BriefingSetMarks(key: ValueKey('budget_row_${p.$1}'), id: p.$1, numbers: p.$3, child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [for (final v in p.$3) lottoBall(v, size: 28)],
            )),
          ],
          const SizedBox(height: 6),
          Text('산 세트를 하나씩 체크하세요 (체크 = 산 번호).', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Colors.grey.shade800)),
          Text('겹치는 번호가 적은 세트부터 골라, 한 장이라도 5등 이상 나올 확률이 높아지게 합니다. 1 · 2등 확률은 어떤 세트든 같습니다.',
              style: TextStyle(fontSize: 10.5, color: Colors.grey.shade600, height: 1.4)),
        ],
      ]),
    );
  }
}
