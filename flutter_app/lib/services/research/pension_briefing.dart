// 연금복권720+ 브리핑 (pn-1.0) — 서버 저장본만 읽는다.
//  관리자: research_results(pension_briefing) · 일반 모드: research_public_extra(lottery = pension, 공개 요약)
import 'package:supabase_flutter/supabase_flutter.dart';

double? _dn(dynamic v) => (v as num?)?.toDouble();
int _i(dynamic v) => (v as num?)?.toInt() ?? 0;
List<Map<String, dynamic>> _maps(dynamic v) => [for (final x in (v as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
Map<String, dynamic> _map(dynamic v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};

class PensionTicket {
  final int group;
  final String number;
  const PensionTicket(this.group, this.number);
  factory PensionTicket.fromJson(Map<String, dynamic> j) => PensionTicket(_i(j['group']), '${j['number'] ?? ''}');
}

class PensionStore {
  final String code, name, region, address;
  final int first, second, lastRound;
  final double? pNext;
  final List<int> rounds;
  const PensionStore({this.code = '', required this.name, this.region = '', this.address = '', this.first = 0, this.second = 0, this.lastRound = 0, this.pNext,
      this.rounds = const []});
  factory PensionStore.fromJson(Map<String, dynamic> j) => PensionStore(
        code: '${j['store_code'] ?? ''}', name: '${j['name'] ?? ''}', region: '${j['region'] ?? ''}',
        address: '${j['address'] ?? ''}', first: _i(j['first']), second: _i(j['second']),
        lastRound: _i(j['last_round']), pNext: _dn(j['p_next']),
        rounds: [for (final r in (j['rounds'] as List? ?? const [])) (r as num).toInt()],
      );
}

/// 제미나이가 창조한 구매 아이디어 (관점 · 생각 · 조 · 끝자리)
class PensionIdea {
  final String lens, idea;
  final List<int> groups;
  final int last1;
  final List<String> last2;
  const PensionIdea({this.lens = '', this.idea = '', this.groups = const [], this.last1 = 0, this.last2 = const []});
  factory PensionIdea.fromJson(Map<String, dynamic> j) => PensionIdea(
        lens: '${j['lens'] ?? ''}', idea: '${j['idea'] ?? ''}',
        groups: [for (final g in (j['groups'] as List? ?? const [])) (g as num).toInt()], last1: _i(j['last1']),
        last2: [for (final x in (j['last2'] as List? ?? const [])) '$x'],
      );
}

/// ④ 구매 가이드 — 어디서(명당 상위 5곳) + 몇 조 + 끝자리 (용지는 번호가 찍혀 진열돼 있다)
class PensionBuy {
  final String status; // ok | waiting
  final String? note, model;
  final String source; // gemini | rule
  final List<int> groups;
  final int? last1;
  final List<String> last2;
  final List<String> why;
  final List<PensionStore> stores;
  final List<PensionIdea> ideas;
  final Map<String, (int, int)> record, recordAi, recordRule; // 항목 → (채점 회차, 맞음)
  final Map<String, double> chance;
  final Map<String, int> backtest; // rounds · group · last1 · last2
  const PensionBuy({this.status = 'waiting', this.note, this.model, this.source = 'rule', this.groups = const [], this.last1,
      this.last2 = const [], this.why = const [], this.stores = const [], this.ideas = const [], this.record = const {},
      this.recordAi = const {}, this.recordRule = const {}, this.chance = const {}, this.backtest = const {}});

  static Map<String, (int, int)> _rec(dynamic v) => {
        for (final e in _map(v).entries) e.key: (((e.value as List)[0] as num).toInt(), ((e.value as List)[1] as num).toInt()),
      };

  factory PensionBuy.fromJson(Map<String, dynamic> j) => PensionBuy(
        status: '${j['status'] ?? 'waiting'}', note: j['note'] as String?, model: j['model'] as String?,
        source: '${j['source'] ?? 'rule'}',
        groups: [for (final g in (j['groups'] as List? ?? const [])) (g as num).toInt()],
        last1: (j['last1'] as num?)?.toInt(),
        last2: [for (final x in (j['last2'] as List? ?? const [])) '$x'],
        why: [for (final x in (j['why'] as List? ?? const [])) '$x'],
        stores: _maps(j['stores']).map(PensionStore.fromJson).toList(),
        ideas: _maps(j['ideas']).map(PensionIdea.fromJson).toList(),
        record: _rec(j['record']), recordAi: _rec(j['record_ai']), recordRule: _rec(j['record_rule']),
        chance: {for (final e in _map(j['chance']).entries) e.key: (e.value as num).toDouble()},
        backtest: {for (final e in _map(j['backtest']).entries) e.key: (e.value as num).toInt()},
      );
}

class PensionHyp {
  final String statement, status;
  final double? z, m;
  const PensionHyp(this.statement, this.status, this.z, this.m);
}

class PensionBriefing {
  final int targetRound, latestRound, numbersEntered;
  final String drawDate;

  /// 번호 엔진: ok | waiting
  final String engineStatus;
  final String? engineNote, engineRule;
  final List<PensionTicket> engineTickets;
  final Map<String, int> groupCounts;

  final List<PensionStore> stores;
  final String? storeRule;
  final double? eventsPerRound;

  /// 가설 트랙: ok | waiting
  final String trackStatus;
  final String? trackNote;
  final List<PensionTicket> trackTickets;
  final List<PensionHyp> trackHyps;
  final int trackTotal;
  final String disclaimer;

  /// 추첨일(목) 아침 8시 최종 점검본이면 true (그 전은 초안)
  final bool isFinal;

  /// ④ 구매 가이드 (관리자 저장본에만)
  final PensionBuy? buy;
  const PensionBriefing({
    required this.targetRound, this.latestRound = 0, this.numbersEntered = 0, this.drawDate = '',
    this.engineStatus = 'waiting', this.engineNote, this.engineRule, this.engineTickets = const [], this.groupCounts = const {},
    this.stores = const [], this.storeRule, this.eventsPerRound,
    this.trackStatus = 'waiting', this.trackNote, this.trackTickets = const [], this.trackHyps = const [], this.trackTotal = 0,
    this.disclaimer = '', this.isFinal = false, this.buy,
  });

  /// 관리자 저장본 (research_results.payload)
  factory PensionBriefing.fromPayload(Map<String, dynamic> p) {
    final e = _map(p['engine']), s = _map(p['stores']), t = _map(p['track']);
    return PensionBriefing(
      targetRound: _i(p['target_round']), latestRound: _i(p['latest_round']), numbersEntered: _i(p['numbers_entered']),
      drawDate: '${p['draw_date'] ?? ''}',
      engineStatus: '${e['status'] ?? 'waiting'}', engineNote: e['note'] as String?, engineRule: e['rule'] as String?,
      engineTickets: _maps(e['tickets']).map(PensionTicket.fromJson).toList(),
      groupCounts: {for (final x in _map(e['group_counts']).entries) x.key: (x.value as num).toInt()},
      stores: _maps(s['stores']).map(PensionStore.fromJson).toList(), storeRule: s['rule'] as String?,
      eventsPerRound: _dn(s['events_per_round']),
      trackStatus: '${t['status'] ?? 'waiting'}', trackNote: t['note'] as String?,
      trackTickets: _maps(t['tickets']).map(PensionTicket.fromJson).toList(),
      trackHyps: [
        for (final u in _maps(t['used'])) PensionHyp('${u['statement'] ?? ''}'.replaceFirst('[연금] ', ''), '${u['status'] ?? ''}', _dn(u['z']), _dn(u['m'])),
      ],
      trackTotal: _i(t['hypotheses_total']),
      isFinal: p['final'] == true,
      buy: p['buy'] is Map ? PensionBuy.fromJson(_map(p['buy'])) : null,
    );
  }

  /// 일반 모드 공개 요약 (research_public_extra.payload)
  factory PensionBriefing.fromPublic(Map<String, dynamic> p) {
    final e = _map(p['engine']), t = _map(p['track']);
    return PensionBriefing(
      targetRound: _i(p['target_round']), drawDate: '${p['draw_date'] ?? ''}',
      engineStatus: '${e['status'] ?? 'waiting'}', engineNote: e['note'] as String?, engineRule: e['rule'] as String?,
      engineTickets: _maps(e['tickets']).map(PensionTicket.fromJson).toList(),
      stores: _maps(p['stores']).map(PensionStore.fromJson).toList(),
      trackStatus: '${t['status'] ?? 'waiting'}', trackNote: t['note'] as String?,
      trackTickets: _maps(t['tickets']).map(PensionTicket.fromJson).toList(),
      trackHyps: [for (final h in (t['hypotheses'] as List? ?? const [])) PensionHyp('$h', '', null, null)],
      disclaimer: '${p['disclaimer'] ?? ''}',
      isFinal: p['final'] == true,
    );
  }

  static Future<PensionBriefing?> loadAdmin() async {
    final rows = await Supabase.instance.client.from('research_results').select('payload')
        .eq('research_type', 'pension_briefing').order('target_round', ascending: false).order('created_at', ascending: false).limit(1);
    if ((rows as List).isEmpty) return null;
    return PensionBriefing.fromPayload(Map<String, dynamic>.from(rows.first['payload'] as Map));
  }

  static Future<PensionBriefing?> loadPublic() async {
    final rows = await Supabase.instance.client.from('research_public_extra').select('payload')
        .eq('lottery', 'pension').order('target_round', ascending: false).limit(1);
    if ((rows as List).isEmpty) return null;
    return PensionBriefing.fromPublic(Map<String, dynamic>.from(rows.first['payload'] as Map));
  }
}
