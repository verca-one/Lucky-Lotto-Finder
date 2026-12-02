// 연금 · 스피또 지방장 (ax-1.0) — 시·군·구 지방장이 복권마다 따로 낸 TOP5 · 최근 성적 (연구소 연금 연구 · 스피또 연구 화면)
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'briefing_store_widgets.dart' show FavoriteStoreStar;

class AgentExtraStore {
  final String code, name, address;
  final int first, second, last;
  const AgentExtraStore(this.code, this.name, this.address, this.first, this.second, this.last);
  factory AgentExtraStore.fromJson(Map<String, dynamic> j) => AgentExtraStore('${j['store_code'] ?? ''}', '${j['name'] ?? ''}',
      '${j['address'] ?? ''}', (j['first'] as num?)?.toInt() ?? 0, (j['second'] as num?)?.toInt() ?? 0, (j['last'] as num?)?.toInt() ?? 0);
}

class AgentExtraRegion {
  final String id;
  final List<AgentExtraStore> top;
  final int stores, events, backHits, backEvents;
  const AgentExtraRegion(this.id, this.top, this.stores, this.events, this.backHits, this.backEvents);
  factory AgentExtraRegion.fromJson(String id, Map<String, dynamic> j) => AgentExtraRegion(
        id,
        [for (final s in (j['top'] as List? ?? const [])) AgentExtraStore.fromJson(Map<String, dynamic>.from(s as Map))],
        (j['stores'] as num?)?.toInt() ?? 0, (j['events'] as num?)?.toInt() ?? 0,
        (j['back_hits'] as num?)?.toInt() ?? 0, (j['back_events'] as num?)?.toInt() ?? 0,
      );
  String get label => id.replaceAll('|', ' ');
  String get sido => id.split('|').first;
  String get sigungu => id.contains('|') ? id.substring(id.indexOf('|') + 1).replaceAll('|', ' ') : id;
}

/// 한 복권(연금 또는 스피또 게임 하나)의 지방장 결과
class AgentExtraBoard {
  final String title, status, unit; // unit: 회 · 차
  final int? latest;
  final List<AgentExtraRegion> regions; // 기록 많은 지역 순
  final int backHits, backEvents;
  const AgentExtraBoard(this.title, this.status, this.unit, this.latest, this.regions, this.backHits, this.backEvents);

  static AgentExtraBoard fromJson(String title, String unit, Map<String, dynamic> j, String latestKey) {
    final regs = <AgentExtraRegion>[
      for (final e in (j['regions'] as Map? ?? const {}).entries)
        AgentExtraRegion.fromJson('${e.key}', Map<String, dynamic>.from(e.value as Map)),
    ]..sort((a, b) => b.events.compareTo(a.events));
    final bt = j['backtest'] is Map ? Map<String, dynamic>.from(j['backtest']) : const <String, dynamic>{};
    return AgentExtraBoard(title, '${j['status'] ?? ''}', unit, (j[latestKey] as num?)?.toInt(), regs,
        (bt['hits'] as num?)?.toInt() ?? 0, (bt['events'] as num?)?.toInt() ?? 0);
  }
}

class AgentExtraData {
  final AgentExtraBoard? pension;
  final List<AgentExtraBoard> speetto;
  const AgentExtraData(this.pension, this.speetto);

  factory AgentExtraData.fromPayload(Map<String, dynamic> p) {
    final pen = p['pension'] is Map ? Map<String, dynamic>.from(p['pension']) : null;
    final sp = p['speetto'] is Map ? Map<String, dynamic>.from(p['speetto']) : const <String, dynamic>{};
    final games = sp['games'] is Map ? Map<String, dynamic>.from(sp['games']) : const <String, dynamic>{};
    return AgentExtraData(
      pen == null ? null : AgentExtraBoard.fromJson('연금복권', '회', pen, 'latest_round'),
      [
        for (final e in games.entries)
          AgentExtraBoard.fromJson('${(e.value as Map)['label'] ?? e.key}', '차', Map<String, dynamic>.from(e.value as Map), 'latest_edition'),
      ],
    );
  }

  static Future<AgentExtraData?> load() async {
    final rows = await Supabase.instance.client.from('research_results').select('payload')
        .eq('research_type', 'agent_extra').order('target_round', ascending: false).limit(1);
    if ((rows as List).isEmpty) return null;
    return AgentExtraData.fromPayload(Map<String, dynamic>.from(rows.first['payload'] as Map));
  }
}

/// 즐겨찾기 지역과 맞는 지방장 지역 (순수 함수) — 이름의 띄어쓰기 · '|' 를 빼고, 한쪽이 다른 쪽을 포함하면 같은 지역으로 봄
AgentExtraRegion? defaultRegion(List<AgentExtraRegion> regions, List<String> favorites) {
  String n(String x) => x.replaceAll(RegExp(r'[\s|]'), '');
  for (final f in favorites) {
    final k = n(f);
    if (k.isEmpty) continue;
    for (final r in regions) {
      final id = n(r.id);
      if (id == k || id.endsWith(k) || id.startsWith(k)) return r;
    }
  }
  return null;
}

/// 판매점 주소 → 지방장 지역 (순수 함수). '경기도 부천시 소사구 …' → 경기|부천시 소사구 → 경기|부천시 순으로 찾음
AgentExtraRegion? regionFromAddress(List<AgentExtraRegion> regions, String address) {
  final w = address.trim().split(RegExp(r'\s+'));
  if (w.length < 2) return null;
  final d = w[0];
  final sido = d.length >= 4 && RegExp(r'^(충청|전라|경상)').hasMatch(d) ? '${d[0]}${d[2]}' : d.substring(0, math.min(2, d.length));
  final ids = {for (final r in regions) r.id.replaceAll(RegExp(r'[\s|]'), ''): r};
  for (final k in [if (w.length > 2) '$sido${w[1]}${w[2]}', '$sido${w[1]}']) {
    if (ids[k] != null) return ids[k];
  }
  return null;
}

/// 내 위치 → 가장 가까운 판매점(좌표 있는 곳)의 주소
Future<String?> nearestStoreAddress() async {
  var perm = await Geolocator.checkPermission();
  if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
  if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) throw '위치 권한이 없습니다';
  final p = await Geolocator.getCurrentPosition(desiredAccuracy: LocationAccuracy.medium, timeLimit: const Duration(seconds: 12));
  for (final r in const [0.02, 0.08, 0.3]) {   // 가까운 범위부터 넓혀 감 (도 단위 약 2 · 9 · 33km)
    final rows = await Supabase.instance.client.from('lottery_stores').select('address,latitude,longitude')
        .gte('latitude', p.latitude - r).lte('latitude', p.latitude + r)
        .gte('longitude', p.longitude - r).lte('longitude', p.longitude + r).limit(300);
    double dist(Map m) => math.pow((m['latitude'] as num) - p.latitude, 2) + math.pow((m['longitude'] as num) - p.longitude, 2) as double;
    final l = [for (final m in rows) if (m['latitude'] != null && m['longitude'] != null) m]..sort((a, b) => dist(a).compareTo(dist(b)));
    if (l.isNotEmpty) return '${l.first['address'] ?? ''}';
  }
  return null;
}

/// 지방장 영역 — lottery: 'pension' | 'speetto'
class AgentExtraSection extends StatefulWidget {
  final String lottery;
  final Color color;
  final Future<AgentExtraData?> Function()? loader;
  final Future<String?> Function()? locate;   // 테스트에서 바꿔 끼움 (기본: 내 위치 → 가까운 판매점 주소)
  const AgentExtraSection({super.key, required this.lottery, required this.color, this.loader, this.locate});
  @override
  State<AgentExtraSection> createState() => _AgentExtraSectionState();
}

class _AgentExtraSectionState extends State<AgentExtraSection> {
  late final Future<AgentExtraData?> _f = () async {
    try {
      return await (widget.loader ?? AgentExtraData.load)();
    } catch (_) {
      return null;
    }
  }();
  final Map<String, String> _pick = {};
  List<String> _favRegions = const []; // 지역 메뉴에서 즐겨찾기한 지역 (긴 이름 = 시·군·구 먼저)

  @override
  void initState() {
    super.initState();
    _loadPrefs();
  }

  String _prefKey(String title) => 'agent_extra_pick_${widget.lottery}_$title';

  /// 고른 지역 기억 · 즐겨찾기 지역 읽기 — 기본이 '기록 많은 지역(부천시 등)'으로만 잡히던 것을 고침
  Future<void> _loadPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final fav = [...prefs.getStringList('favorite_regions') ?? const <String>[]]..sort((a, b) => b.length.compareTo(a.length));
      final saved = {
        for (final k in prefs.getKeys())
          if (k.startsWith('agent_extra_pick_${widget.lottery}_')) k.substring('agent_extra_pick_${widget.lottery}_'.length): prefs.getString(k) ?? '',
      };
      if (!mounted) return;
      setState(() {
        _favRegions = fav;
        for (final e in saved.entries) {
          _pick.putIfAbsent(e.key, () => e.value);
        }
      });
    } catch (_) {} // 못 읽으면 기록 많은 지역 그대로
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<AgentExtraData?>(
      future: _f,
      builder: (context, s) {
        final d = s.data;
        final boards = d == null ? const <AgentExtraBoard>[] : (widget.lottery == 'pension' ? [if (d.pension != null) d.pension!] : d.speetto);
        return Container(
          key: ValueKey('agent_extra_${widget.lottery}'),
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16),
              border: Border.all(color: widget.color.withValues(alpha: 0.25))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(Icons.groups_2_rounded, color: widget.color),
              const SizedBox(width: 6),
              const Expanded(child: Text('지방장 (시·군·구별)', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900))),
            ]),
            Text('로또 지방장과 같은 시·군·구 지방장이 이 복권만 따로 연구한 TOP5 · 최근 다시 뽑아 본 성적',
                style: TextStyle(fontSize: 10.5, color: Colors.grey.shade700)),
            const SizedBox(height: 8),
            if (s.connectionState != ConnectionState.done)
              const Center(child: Padding(padding: EdgeInsets.all(8), child: CircularProgressIndicator(strokeWidth: 2)))
            else if (boards.isEmpty)
              Text('지방장 연구 결과가 아직 없습니다 (서버 매일 17시).', style: TextStyle(fontSize: 12, color: Colors.orange.shade900))
            else
              for (final b in boards) _board(b),
          ]),
        );
      },
    );
  }

  bool _locating = false;

  Future<void> _myRegion(AgentExtraBoard b) async {
    setState(() => _locating = true);
    String msg;
    try {
      final addr = await (widget.locate ?? nearestStoreAddress)();
      final r = addr == null ? null : regionFromAddress(b.regions, addr);
      if (r != null) {
        _choose(b, r.id);
        msg = '내 위치: ${r.label}';
      } else {
        msg = addr == null ? '근처 판매점을 찾지 못했습니다' : '내 위치(${addr.split(' ').take(2).join(' ')})의 지방장 기록이 없습니다';
      }
    } catch (e) {
      msg = '내 위치를 확인하지 못했습니다: $e';
    }
    if (!mounted) return;
    setState(() => _locating = false);
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(msg)));
  }

  void _choose(AgentExtraBoard b, String id) {
    setState(() => _pick[b.title] = id);
    SharedPreferences.getInstance().then((p) => p.setString(_prefKey(b.title), id));
  }

  Widget _board(AgentExtraBoard b) {
    if (b.status != 'ok' || b.regions.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text('${b.title}: ${b.status == 'data_invalid' ? '예전 기록 정리 필요' : '기록 없음 — 다시 수집 중'}',
            style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
      );
    }
    final byFav = defaultRegion(b.regions, _favRegions);
    final picked = b.regions.where((r) => r.id == _pick[b.title]).firstOrNull;
    final sel = picked ?? byFav ?? b.regions.first;
    final why = picked != null ? '고른 지역' : byFav != null ? '즐겨찾기 지역' : '기록이 가장 많은 지역 (지역을 고르면 기억합니다)';
    final rate = b.backEvents == 0 ? 0 : (100 * b.backHits / b.backEvents).round();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${b.title} · 지방장 ${b.regions.length}명${b.latest == null ? '' : ' · ${b.latest}${b.unit}까지'}',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w900, color: widget.color)),
        Text('전체 성적: 지역 1·2등 ${b.backEvents}건 중 ${b.backHits}건이 그 지역 TOP5 안 ($rate%)',
            style: TextStyle(fontSize: 10.5, color: Colors.grey.shade700)),
        const SizedBox(height: 6),
        // 도 → 시·군·구 두 단계로 고른다 (2026-12-02 사용자 지시 — '경기 부천시'를 한 목록에 다 늘어놓지 않음)
        Row(children: [
          // 내 위치 → 가까운 판매점 주소로 내 시·군·구 지방장 (2026-12-02 사용자 지시)
          OutlinedButton.icon(
            key: ValueKey('agent_extra_here_${b.title}'),
            onPressed: _locating ? null : () => _myRegion(b),
            style: OutlinedButton.styleFrom(foregroundColor: widget.color, visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8)),
            icon: _locating
                ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.my_location_rounded, size: 16),
            label: const Text('내 위치', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
          ),
          const SizedBox(width: 8),
          DropdownButton<String>(
            key: ValueKey('agent_extra_sido_${b.title}'),
            value: sel.sido,
            items: [
              for (final d in {for (final r in b.regions) r.sido})
                DropdownMenuItem(value: d, child: Text(d, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700))),
            ],
            onChanged: (d) {
              if (d == null || d == sel.sido) return;
              _choose(b, b.regions.firstWhere((r) => r.sido == d).id);   // 그 도에서 기록 많은 곳 먼저
            },
          ),
          const SizedBox(width: 10),
          Expanded(
            child: DropdownButton<String>(
              key: ValueKey('agent_extra_pick_${b.title}'),
              isExpanded: true,
              value: sel.id,
              items: [
                for (final r in b.regions.where((r) => r.sido == sel.sido))
                  DropdownMenuItem(value: r.id, child: Text('${r.sigungu} · 기록 ${r.events}건 · 판매점 ${r.stores}곳', style: const TextStyle(fontSize: 12.5))),
              ],
              onChanged: (v) => _choose(b, v ?? sel.id),
            ),
          ),
        ]),
        Text('지금 보는 곳: $why', key: ValueKey('agent_extra_why_${b.title}'), style: TextStyle(fontSize: 10.5, color: Colors.grey.shade700)),
        Text('이 지방장 성적: 지역 1·2등 ${sel.backEvents}건 중 ${sel.backHits}건 TOP5 안',
            style: TextStyle(fontSize: 10.5, color: Colors.grey.shade700)),
        for (final e in sel.top.asMap().entries)
          Container(
            margin: const EdgeInsets.only(top: 6),
            padding: const EdgeInsets.fromLTRB(10, 6, 0, 6),
            decoration: BoxDecoration(color: widget.color.withValues(alpha: 0.05), borderRadius: BorderRadius.circular(10)),
            child: Row(children: [
              SizedBox(width: 22, child: Text('${e.key + 1}', style: TextStyle(fontWeight: FontWeight.w900, color: widget.color))),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(e.value.name, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
                  Text('${e.value.address} · 최근 ${e.value.last}${b.unit}', maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 10.5, color: Colors.grey.shade600)),
                ]),
              ),
              Text('역대 1등 ${e.value.first}회 · 2등 ${e.value.second}회', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800)),
              if (e.value.code.isNotEmpty) FavoriteStoreStar(code: e.value.code, name: e.value.name),
            ]),
          ),
      ]),
    );
  }
}
