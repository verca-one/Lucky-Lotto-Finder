// 관리자 메뉴 › 이미 산 번호 피해서 사기 (2026-12-18 사용자 지시)
//   본 브리핑에서 체크한 세트 = 산 번호. 그 번호를 피해(덜 쓰인 번호부터 · 새 세트끼리도 안 겹치게) 금액만큼 새 세트를 뽑는다.
//   폰 안 계산만 — 서버 저장 · 등록 없음. 세트 하나의 당첨 확률은 그대로이고, 넓어지는 것은 덮는 번호뿐이다.
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/research/ai_dept_status.dart';
import '../services/research/briefing_hit_check.dart';
import '../widgets/briefing_buy_card.dart';
import '../widgets/briefing_set_marks.dart' show kBriefingCheckedKey;
import '../widgets/budget_pick_card.dart' show BudgetSet;
import '../widgets/purchase_recommend_card.dart' show lottoBall;

/// 산 세트들이 덜 쓴 번호부터 6개씩 n세트 (순수 함수) — 같은 횟수면 무작위, 뽑은 번호는 쓴 것으로 쳐서 새 세트끼리도 안 겹침
List<List<int>> avoidBoughtSets(List<List<int>> bought, int n, Random rng) {
  final use = {for (var v = 1; v <= 45; v++) v: 0};
  for (final s in bought) {
    for (final v in s) {
      use[v] = use[v]! + 1;
    }
  }
  final out = <List<int>>[];
  for (var i = 0; i < n; i++) {
    final order = use.keys.toList()..shuffle(rng);
    order.sort((a, b) => use[a]!.compareTo(use[b]!)); // 안정 정렬 — 같은 횟수끼리는 섞인 순서 그대로
    final s = order.take(6).toList()..sort();
    for (final v in s) {
      use[v] = use[v]! + 1;
    }
    out.add(s);
  }
  return out;
}

class AdminAvoidBoughtScreen extends StatefulWidget {
  final Future<List<BudgetSet>> Function()? loader; // 본 브리핑에서 체크한(산) 세트 — 테스트용 주입
  const AdminAvoidBoughtScreen({super.key, this.loader});
  @override
  State<AdminAvoidBoughtScreen> createState() => _AdminAvoidBoughtScreenState();
}

class _AdminAvoidBoughtScreenState extends State<AdminAvoidBoughtScreen> {
  static const _c = Color(0xFF00695C);
  final _money = TextEditingController(text: '5000');
  List<BudgetSet>? _bought;
  List<List<int>> _sets = const [];

  static Future<List<BudgetSet>> _load() async {
    final target = AiDeptStatus.targetRound(DateTime.now());
    final checked = {...?(await SharedPreferences.getInstance()).getStringList(kBriefingCheckedKey)};
    final picks = buyPicks(await BriefingHitCheck.load(), target, await loadBriefingAlloc(target));
    return [for (final p in picks) if (checked.contains(p.$1)) p];
  }

  @override
  void initState() {
    super.initState();
    (widget.loader ?? _load)().then((b) {
      if (mounted) setState(() => _bought = b);
    }).catchError((_) {
      if (mounted) setState(() => _bought = const []);
    });
  }

  @override
  void dispose() {
    _money.dispose();
    super.dispose();
  }

  Widget _row(List<int> s) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [for (final v in s) lottoBall(v, size: 28)]),
      );

  @override
  Widget build(BuildContext context) {
    final bought = _bought;
    final n = (int.tryParse(_money.text) ?? 0) ~/ 1000;
    final covered = {for (final b in bought ?? const <BudgetSet>[]) ...b.$3};
    return Scaffold(
      appBar: AppBar(title: const Text('이미 산 번호 피해서 사기'), backgroundColor: _c, foregroundColor: Colors.white),
      body: bought == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(16), children: [
              Text('이미 산 번호 — ${bought.length}세트 · 번호 ${covered.length}개',
                  key: const ValueKey('avoid_bought_title'), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: _c)),
              Text('본 브리핑에서 체크한 세트를 산 번호로 가져옵니다.', style: TextStyle(fontSize: 11.5, color: Colors.grey.shade700)),
              if (bought.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text('체크한 세트가 없습니다. 본 브리핑에서 산 세트를 체크하고 다시 여세요. (지금 돌리면 번호 45개에서 고르게 뽑습니다.)',
                      style: TextStyle(fontSize: 12.5, color: Colors.orange.shade900)),
                ),
              for (final b in bought) ...[
                Padding(padding: const EdgeInsets.only(top: 8), child: Text(b.$2, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: Colors.grey.shade800))),
                _row(b.$3),
              ],
              const Divider(height: 28),
              Row(children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('avoid_money'),
                    controller: _money,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: const InputDecoration(isDense: true, border: OutlineInputBorder(), suffixText: '원', labelText: '추가로 살 금액 (1,000원 = 1세트)'),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  key: const ValueKey('avoid_spin'),
                  style: FilledButton.styleFrom(backgroundColor: _c),
                  onPressed: n < 1 ? null : () => setState(() => _sets = avoidBoughtSets([for (final b in bought) b.$3], n, Random())),
                  child: Text(n < 1 ? '돌리기' : '돌리기 ($n세트)', style: const TextStyle(fontWeight: FontWeight.w800)),
                ),
              ]),
              if (_sets.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text('피해서 뽑은 ${_sets.length}세트 · ${_sets.length * 1000}원 — 새로 덮는 번호 ${{for (final s in _sets) ...s}.difference(covered).length}개',
                    key: const ValueKey('avoid_result'), style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900)),
                for (final s in _sets) _row(s),
              ],
              const SizedBox(height: 14),
              Text('산 세트들이 안 쓴 번호부터(다 쓰였으면 가장 덜 쓰인 번호부터) 채우고, 새 세트끼리도 겹치지 않게 뽑습니다. 누를 때마다 다시 뽑습니다. '
                  '세트 하나의 당첨 확률은 어떤 번호든 같고, 달라지는 것은 한 판이 덮는 번호의 넓이뿐입니다.',
                  style: TextStyle(fontSize: 10.5, color: Colors.grey.shade600, height: 1.4)),
            ]),
    );
  }
}
