// 프라임 탭 (2026-12-20 사용자 지시) — 복권재미 오른쪽. 구독한 사람만 보인다(primeNotifier · 지금은 관리자 미리 보기).
//   대시보드: ① 추천번호 5세트(5천 원어치) — 본 브리핑 세트 중 회차 번호로 고정한 무작위 5세트, 묶음 이름(비인기 등)은 숨김
//             ② 가설 명당 — 판매점 · 가설 내용 · [지도](외부 내비) · [즐겨찾기]
//   앱은 저장본만 읽는다. shortcut: 연구 표(research_results · research_predictions)를 바로 읽음, 구독자에게 열기 전에 공개 전용 표로 옮길 것
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/favorites_notifier.dart' show notifyFavoritesChanged;
import '../services/research/ai_dept_status.dart';
import '../services/research/briefing_hit_check.dart';
import '../services/research/hypothesis_track.dart';
import '../services/supabase_service.dart' show SupabaseService;
import '../widgets/admin_region_store_widgets.dart' show showStoreNavSheet;
import '../widgets/briefing_buy_card.dart';
import '../widgets/budget_pick_card.dart' show BudgetSet;
import '../widgets/purchase_recommend_card.dart' show lottoBall;

const kPrimeSets = 5; // 5천 원어치

/// 본 브리핑 세트 중 [n]세트 — 회차 번호로 고정한 무작위 (같은 회차는 늘 같은 5세트)
List<List<int>> primePick(List<BudgetSet> pool, int target, {int n = kPrimeSets}) =>
    ([for (final p in pool) p.$3]..shuffle(Random(target))).take(n).toList();

/// 가설 명당 한 곳 — (판매점, 가설 문장, 좌표)
typedef PrimeStore = (TrackStore, String?, LatLng?);

class PrimeScreen extends StatefulWidget {
  const PrimeScreen({super.key});
  @override
  State<PrimeScreen> createState() => _PrimeScreenState();
}

class _PrimeScreenState extends State<PrimeScreen> {
  late int _target;
  late Future<List<List<int>>> _sets;
  late Future<List<PrimeStore>> _storesF;
  Set<String> _fav = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _target = AiDeptStatus.targetRound(DateTime.now());
    _sets = _loadSets(_target);
    _storesF = _loadStores(_target);
    SharedPreferences.getInstance().then((p) {
      if (mounted) setState(() => _fav = {...?p.getStringList('favorite_stores')});
    });
  }

  static Future<List<List<int>>> _loadSets(int target) async =>
      primePick(buyPicks(await BriefingHitCheck.load(), target, await loadBriefingAlloc(target)), target);

  static Future<List<PrimeStore>> _loadStores(int target) async {
    final t = await HypothesisTrack.load(target) ?? await HypothesisTrack.load(target - 1);
    if (t == null) return const [];
    final info = {for (final s in await SupabaseService.getStoresByCodes([for (final s in t.stores) s.code])) s.dhlotteryCode: s};
    return [
      for (final s in t.stores)
        (s, t.whyOf(s), (info[s.code]?.latitude != null && info[s.code]?.longitude != null) ? LatLng(info[s.code]!.latitude!, info[s.code]!.longitude!) : null),
    ];
  }

  Future<void> _toggleFav(String code) async {
    final p = await SharedPreferences.getInstance();
    final f = {...?p.getStringList('favorite_stores')};
    f.contains(code) ? f.remove(code) : f.add(code);
    await p.setStringList('favorite_stores', f.toList());
    notifyFavoritesChanged();
    if (mounted) setState(() => _fav = f);
  }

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

  Widget _wait() => const Padding(padding: EdgeInsets.all(12), child: Center(child: CircularProgressIndicator(strokeWidth: 2)));

  Widget _numbers() => FutureBuilder<List<List<int>>>(
        future: _sets,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) return _wait();
          final sets = snap.data ?? const [];
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (sets.isEmpty)
              Text('이번 주 추천번호는 아직 준비 중입니다.', style: TextStyle(fontSize: 12.5, color: Colors.grey.shade700))
            else
              for (final (i, s) in sets.indexed)
                Padding(
                  key: ValueKey('prime_set_$i'),
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(children: [
                    SizedBox(width: 22, child: Text('${i + 1}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900, color: Colors.black54))),
                    Expanded(child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [for (final v in s) lottoBall(v, size: 32)])),
                  ]),
                ),
            Text('※ 추천번호는 당첨을 보장하지 않습니다. 모든 조합의 1등 확률은 같습니다(1/8,145,060).',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.deepOrange.shade800)),
          ]);
        },
      );

  Widget _storeList() => FutureBuilder<List<PrimeStore>>(
        future: _storesF,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) return _wait();
          final list = snap.data ?? const [];
          if (list.isEmpty) return Text('이번 주 가설 명당은 아직 준비 중입니다.', style: TextStyle(fontSize: 12.5, color: Colors.grey.shade700));
          return Column(children: [
            for (final (s, why, point) in list)
              Container(
                key: ValueKey('prime_store_${s.code}'),
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFF3E5F5).withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFF8E24AA).withValues(alpha: 0.3)),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(child: Text(s.name, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900))),
                    IconButton(
                      key: ValueKey('prime_fav_${s.code}'),
                      tooltip: _fav.contains(s.code) ? '즐겨찾기 빼기' : '즐겨찾기',
                      visualDensity: VisualDensity.compact,
                      icon: Icon(_fav.contains(s.code) ? Icons.star_rounded : Icons.star_border_rounded,
                          color: _fav.contains(s.code) ? const Color(0xFFFFB300) : Colors.grey),
                      onPressed: () => _toggleFav(s.code),
                    ),
                    IconButton(
                      key: ValueKey('prime_map_${s.code}'),
                      tooltip: '지도 · 길찾기',
                      visualDensity: VisualDensity.compact,
                      icon: Icon(Icons.map_rounded, color: point == null ? Colors.grey : const Color(0xFF1565C0)),
                      onPressed: point == null ? null : () => showStoreNavSheet(context, name: s.name, point: point),
                    ),
                  ]),
                  if (s.address.isNotEmpty) Text(s.address, style: TextStyle(fontSize: 11.5, color: Colors.grey.shade700)),
                  if (why != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text('가설: $why', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF4A148C), height: 1.35)),
                    ),
                ]),
              ),
            Text('가설 명당은 가설을 바탕으로 고른 판매점이며, 당첨을 보장하지 않습니다.', style: TextStyle(fontSize: 10.5, color: Colors.grey.shade600)),
          ]);
        },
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
                  Text('$_target회 · 추천번호 5세트 · 가설 명당', style: const TextStyle(color: Colors.white70, fontSize: 12.5)),
                ]),
              ),
            ]),
          ),
          _section('추천번호 5세트', Icons.confirmation_number_rounded, const Color(0xFFD84315), _numbers()),
          _section('가설 명당', Icons.storefront_rounded, const Color(0xFF6A1B9A), _storeList()),
        ]),
      );
}
