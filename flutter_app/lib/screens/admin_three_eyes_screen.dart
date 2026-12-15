// 삼안엔진 (2026-12-15 사용자 지시) — AI 회의(lotto_council)에서 각 AI 가 낸 관점을 그대로 고정한 세 엔진: 지피티 · 뮤즈 · 클로드
//   서버(research_council.py)가 매주 사전 등록한 번호와 추첨 뒤 성적만 읽는다. 앱은 계산 · 저장하지 않는다.
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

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

/// 엔진별 알고리즘 — 처음 버전의 계산 순서 (버전이 올라가면 연구 기록의 '고친 내용'이 그 위에 쌓이고, 함수 원문은 연구소에서 그대로 볼 수 있다)
const kEngineSteps = {
  'council_muse': [
    '1회부터 직전 회차까지, 번호마다 ① 보너스로 나온 횟수 ② 본번호로 나온 횟수 ③ 직전 회차 보너스 번호와 같은 회차에 본번호로 같이 나온 횟수를 셉니다.',
    '세 값을 45개 번호 안에서 표준화(평균 0 · 표준편차 1)합니다.',
    '점수 = ① − 0.3 × ② − 0.4 × ③. 보너스로는 자주 뽑혔는데 본번호로는 덜 나왔고, 직전 보너스와는 잘 안 붙던 번호가 높습니다.',
    '점수 1~3위를 고정수로 모든 세트에 넣고, 4~18위를 순서대로 3개씩 붙여 세트를 만듭니다. 정해진 세트 수만큼만 앞에서부터 냅니다.',
  ],
  'council_gpt': [
    '1회부터 직전 회차까지, 번호가 "몇 회 쉬었을 때 바로 다음 회차에 나왔는지"를 전부 셉니다 (쉰 기간은 20회까지 따로, 그 이상은 한 묶음).',
    '쉰 기간별 재등장 비율 = (그 기간을 쉰 뒤 나온 횟수 + 12) ÷ (그 기간을 쉰 횟수 + 90). 표본이 적은 기간은 우연 확률 6/45 쪽으로 당겨집니다.',
    '지금 각 번호가 쉰 기간에 해당하는 재등장 비율을 그 번호의 점수로 줍니다.',
    '점수 상위 30개를 5묶음에 겹치지 않게 돌아가며 나눕니다 (1 · 6 · 11…위가 첫 세트). 정해진 세트 수만큼만 앞에서부터 냅니다.',
  ],
  'council_claude': [
    '최근 10회 당첨번호에서 끝수(일의 자리 0~9)별 출현 횟수를 셉니다.',
    '끝수 출현이 많은 번호 상위 10개를 씨앗 후보로 잡고, 회차 번호로 고정한 난수로 그중 5개를 고릅니다.',
    '1회부터 직전 회차까지 번호 쌍이 같은 회차에 같이 나온 횟수(궁합)를 셉니다.',
    '씨앗마다 궁합이 높은 번호 5개를 붙여 세트를 만듭니다 (이미 다른 세트에 쓴 번호는 뒤로). 정해진 세트 수만큼만 앞에서부터 냅니다.',
  ],
};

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

/// 연구 기록 한 건 (서버 research_council_evolve.py 가 남긴 payload)
typedef LabEntry = (int round, Map<String, dynamic> payload);

const kLabStatus = {'candidate': '후보 등록', 'promoted': '새 버전으로 올림', 'dropped': '후보 버림', 'rejected': '탈락'};

/// 연구 기록 한 줄 요약 (순수 함수)
String evolveLine(int round, Map<String, dynamic> p) {
  final v = '${p['version'] ?? ''}';
  final note = '${p['note'] ?? ''}'.trim();
  return switch ('${p['status']}') {
    'candidate' => '$round회 · 후보 등록 $v — 두 구간 채점 통과, 실전 16회차 동안 지금 버전과 나란히 채점',
    'promoted' => '$round회 · 새 버전 $v 로 올림 — $note',
    'dropped' => '$round회 · 후보 $v 버림 — $note',
    'rejected' => '$round회 · 조수 안 탈락${note.isEmpty ? '' : ' — $note'}',
    _ => '$round회 · ${p['status']}',
  };
}

/// 엔진별 연구 기록 (최근 것 먼저) — research_results(council_evolve)
Future<Map<String, List<LabEntry>>> loadEvolveLog() async {
  final rows = await Supabase.instance.client.from('research_results').select('model_version,target_round,payload')
      .eq('research_type', 'council_evolve').order('target_round', ascending: false).limit(150);
  final out = <String, List<LabEntry>>{};
  for (final r in rows as List) {
    out.putIfAbsent('${r['model_version']}', () => []).add(((r['target_round'] as num).toInt(), Map<String, dynamic>.from(r['payload'] as Map)));
  }
  return out;
}

/// 엔진별 최신 상세 (번호별 근거 · 고정수 · 되짚기) — research_results(council_detail), 서버 research_council.py 가 저장
Future<Map<String, Map<String, dynamic>>> loadEngineDetails() async {
  final rows = await Supabase.instance.client.from('research_results').select('model_version,target_round,payload')
      .eq('research_type', 'council_detail').order('target_round', ascending: false).limit(12);
  final out = <String, Map<String, dynamic>>{};
  for (final r in rows as List) {
    out.putIfAbsent('${r['model_version']}', () => {...Map<String, dynamic>.from(r['payload'] as Map), 'target_round': r['target_round']});
  }
  return out;
}

/// 번호별 근거 표 — 엔진이 고른 번호마다 재료 값 (자주 쓴 번호부터)
class EngineNumberTable extends StatelessWidget {
  final Map<String, dynamic> detail;
  final Color color;
  const EngineNumberTable({super.key, required this.detail, required this.color});

  @override
  Widget build(BuildContext context) {
    final nums = [for (final e in (detail['numbers'] as List? ?? const [])) Map<String, dynamic>.from(e as Map)];
    final core = {for (final c in (detail['core'] as List? ?? const [])) (c as num).toInt()};
    final bt = [for (final e in (detail['backtest'] as List? ?? const [])) Map<String, dynamic>.from(e as Map)];
    const head = TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: Colors.black54);
    const cell = TextStyle(fontSize: 11.5);
    Widget row(List<Widget> c) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 1.5),
        child: Row(children: [for (final (i, w) in c.indexed) Expanded(flex: i == 0 ? 3 : 2, child: w)]));
    return Column(key: const ValueKey('engine_detail'), crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('${detail['target_round']}회 근거 — 직전 보너스 ${detail['prev_bonus']}'
          '${core.isEmpty ? ' · 고정수 없음(번호를 나눠 씀)' : ' · 고정수 ${core.join(' · ')} (5세트 모두에 들어감)'}',
          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800)),
      const SizedBox(height: 4),
      row(const [Text('번호(쓴 세트)', style: head), Text('보너스로', style: head), Text('본번호로', style: head), Text('쉰 회차', style: head),
        Text('그때 재등장', style: head), Text('끝수 흐름', style: head)]),
      for (final n in nums)
        row([
          Text('${n['n']}${core.contains(n['n']) ? ' ★' : ''} (${n['used']})', style: cell.copyWith(fontWeight: FontWeight.w800, color: color)),
          Text('${n['bonus']}회', style: cell),
          Text('${n['main']}회', style: cell),
          Text('${n['gap']}회', style: cell),
          Text(n['gap_rate'] == null ? '-' : '${((n['gap_rate'] as num) * 100).toStringAsFixed(1)}%', style: cell),
          Text('${n['end10']}번', style: cell),
        ]),
      const SizedBox(height: 4),
      Text('보너스로 · 본번호로 = 역대 나온 횟수 / 쉰 회차 = 마지막으로 나온 뒤 지난 회차 / 그때 재등장 = 과거에 그만큼 쉰 번호가 바로 다음 회차에 나온 비율(우연 13.3%) '
          '/ 끝수 흐름 = 최근 10회에 같은 끝수가 나온 횟수(우연 6번).',
          style: TextStyle(fontSize: 10.5, color: Colors.grey.shade600, height: 1.4)),
      if (bt.length == 2)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text('이 버전 되짚기(세트당 맞은 개수 · 3개 이상 세트): 51~300회 ${(bt[0]['avg'] as num).toStringAsFixed(3)} · ${bt[0]['ge3']}/${bt[0]['sets']}'
              ' / 301회~ ${(bt[1]['avg'] as num).toStringAsFixed(3)} · ${bt[1]['ge3']}/${bt[1]['sets']} (우연 0.800)',
              style: TextStyle(fontSize: 11, color: Colors.grey.shade700, height: 1.4)),
        ),
    ]);
  }
}

class AdminThreeEyesScreen extends StatefulWidget {
  final Future<List<HitRound>> Function()? loader;
  final Future<Map<String, List<LabEntry>>> Function()? logLoader;
  final Future<Map<String, Map<String, dynamic>>> Function()? detailLoader;
  const AdminThreeEyesScreen({super.key, this.loader, this.logLoader, this.detailLoader});
  @override
  State<AdminThreeEyesScreen> createState() => _AdminThreeEyesScreenState();
}

class _AdminThreeEyesScreenState extends State<AdminThreeEyesScreen> {
  late Future<List<HitRound>> _f = (widget.loader ?? BriefingHitCheck.load)();
  Map<String, List<LabEntry>> _log = const {};
  Map<String, Map<String, dynamic>> _detail = const {};

  @override
  void initState() {
    super.initState();
    (widget.logLoader ?? loadEvolveLog)().then((l) {
      if (mounted) setState(() => _log = l);
    }).catchError((_) {}); // 기록을 못 읽어도 화면은 그대로
    (widget.detailLoader ?? loadEngineDetails)().then((d) {
      if (mounted) setState(() => _detail = d);
    }).catchError((_) {});
  }

  Widget _engine(List<HitRound> rounds, (String, String, String, String, Color) e) {
    final (key, name, view, _, c) = e;
    HitGroup? of(HitRound x) => x.groups.where((g) => g.def.key == key && g.registered).firstOrNull;
    final next = rounds.where((x) => !x.drawn && of(x) != null).firstOrNull;
    final last = rounds.where((x) => x.drawn && of(x) != null).firstOrNull;
    final rec = engineRecord(rounds, key);
    final ver = (next ?? last) == null ? null : of((next ?? last)!)!.version; // 지금 버전 (발전하면 올라감)
    final log = _log[key] ?? const <LabEntry>[];
    return Card(
      key: ValueKey('eye_$key'),
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: c.withValues(alpha: 0.35))),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('$name${ver == null ? '' : ' · $ver'}', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: c)),
          const SizedBox(height: 4),
          Text(view, style: TextStyle(fontSize: 12, color: Colors.grey.shade800, height: 1.45)),
          const SizedBox(height: 10),
          Text(next == null ? '이번 회차 번호 — 아직 등록 전 (월요일 공개 뒤 서버가 등록)' : '${next.round}회 번호 · ${of(next)!.sets.length}세트 (본 브리핑 몫만큼만 만듭니다)',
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
          if (log.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('연구소: ${evolveLine(log.first.$1, log.first.$2)}', maxLines: 2, overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: Colors.grey.shade800, height: 1.4)),
            ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              key: ValueKey('eye_lab_$key'),
              style: OutlinedButton.styleFrom(foregroundColor: c, side: BorderSide(color: c)),
              onPressed: () => Navigator.push(context, MaterialPageRoute(
                  builder: (_) => EngineLabScreen(engine: e, rounds: rounds, detail: _detail[key], log: log))),
              icon: const Icon(Icons.settings_suggest_rounded, size: 18),
              label: Text('$name 열기 — 번호 · 알고리즘 · 근거 · 채점 · 연구소(${log.length}건)', style: const TextStyle(fontWeight: FontWeight.w800)),
            ),
          ),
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
              Text('세 AI 가 회의에서 낸 관점을 대표하는 엔진입니다. 매주 월요일 공개 뒤 번호를 사전 등록하고, 추첨 뒤 실제 번호로 판정합니다. '
                  '엔진마다 연구소가 있고, 조수(제미나이)가 당첨 기록을 보고 같은 관점 안에서 고친 안을 냅니다.',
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

/// 엔진 화면 — 부속 다섯 탭: 번호 · 알고리즘 · 근거 · 채점 · 연구소 (2026-12-16 사용자 지시: 번호만 있으면 엔진이 아니다)
class EngineLabScreen extends StatelessWidget {
  final (String, String, String, String, Color) engine;
  final List<HitRound> rounds;
  final Map<String, dynamic>? detail;
  final List<LabEntry> log;
  const EngineLabScreen({super.key, required this.engine, required this.rounds, this.detail, this.log = const []});

  Widget _title(String t, Color c) => Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 6),
      child: Text(t, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: c)));

  Widget _attempt(LabEntry e, Color c) {
    final (round, p) = e;
    final bt = Map<String, dynamic>.from(p['backtest'] as Map? ?? const {});
    String avgs(String k) => [for (final x in (bt[k] as List? ?? const [])) ((x as Map)['avg'] as num).toStringAsFixed(3)].join(' / ');
    final small = TextStyle(fontSize: 12, color: Colors.grey.shade800, height: 1.45);
    final st = '${p['status']}';
    return Container(
      key: ValueKey('lab_${round}_$st'),
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: c.withValues(alpha: 0.05), borderRadius: BorderRadius.circular(10)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('$round회 · ${kLabStatus[st] ?? st}${p['version'] == null ? '' : ' · ${p['version']}'}',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w900, color: st == 'rejected' || st == 'dropped' ? Colors.grey.shade700 : c)),
        if ('${p['observe'] ?? ''}'.isNotEmpty) Text('관찰: ${p['observe']}', style: small),
        if ('${p['reason'] ?? ''}'.isNotEmpty) Text('고친 내용: ${p['reason']}', style: small),
        if (bt['cur'] != null && bt['new'] != null)
          Text('채점(51~300회 / 301회~, 세트당 맞은 개수): 지금 ${avgs('cur')} → 고친 안 ${avgs('new')}',
              style: small.copyWith(fontWeight: FontWeight.w800)),
        if ('${p['note'] ?? ''}'.isNotEmpty) Text('결과: ${p['note']}', style: small),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final (key, name, view, back, c) = engine;
    HitGroup? of(HitRound x) => x.groups.where((g) => g.def.key == key && g.registered).firstOrNull;
    final next = rounds.where((x) => !x.drawn && of(x) != null).firstOrNull;
    final mine = [
      for (final r in rounds.where((r) => r.drawn))
        if (of(r) case final g?) (r, g),
    ];
    final rec = engineRecord(rounds, key);
    final bt = [for (final e in (detail?['backtest'] as List? ?? const [])) Map<String, dynamic>.from(e as Map)];
    final core = [for (final x in (detail?['core'] as List? ?? const [])) '$x'];
    final none = TextStyle(fontSize: 12.5, color: Colors.grey.shade700, height: 1.45);
    Widget page(List<Widget> children) => ListView(padding: const EdgeInsets.all(14), children: children);
    // 엔진의 부속 다섯 가지 — 번호(출력) · 알고리즘(계산 순서) · 근거(재료 값) · 채점(실전 · 되짚기) · 연구소(조수의 연구 기록)
    return DefaultTabController(
      length: 5,
      child: Scaffold(
        appBar: AppBar(
          title: Text('$name${detail?['version'] == null ? '' : ' · ${detail!['version']}'}', style: const TextStyle(fontWeight: FontWeight.w800)),
          backgroundColor: c,
          foregroundColor: Colors.white,
          bottom: const TabBar(
            key: ValueKey('engine_parts'),
            isScrollable: true, tabAlignment: TabAlignment.start,
            labelColor: Colors.white, unselectedLabelColor: Colors.white70, indicatorColor: Colors.amber,
            labelStyle: TextStyle(fontWeight: FontWeight.w900),
            tabs: [Tab(text: '번호'), Tab(text: '알고리즘'), Tab(text: '근거'), Tab(text: '채점'), Tab(text: '연구소')],
          ),
        ),
        body: TabBarView(children: [
          // ── 번호
          page([
            Text(view, style: TextStyle(fontSize: 12.5, color: Colors.grey.shade800, height: 1.45)),
            _title(next == null ? '이번 회차 번호' : '${next.round}회 번호 · ${of(next)!.sets.length}세트', c),
            if (next == null) Text('아직 등록 전 — 월요일 공개 뒤 서버가 본 브리핑 몫만큼만 만듭니다.', style: none),
            if (next != null)
              for (final st in of(next)!.sets)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [for (final n in st.numbers) lottoBall(n, size: 34)]),
                ),
            if (detail != null)
              Text('직전 보너스 ${detail!['prev_bonus']}${core.isEmpty ? '' : ' · 고정수 ${core.join(' · ')}'} — 번호마다의 재료 값은 [근거] 탭에 있습니다.', style: none),
            Text('세트 수는 본 브리핑 몫으로 정해집니다 (기본 1세트, 최근 성적이 우연을 넘으면 2세트).', style: none),
          ]),
          // ── 알고리즘
          page([
            _title('계산 순서', c),
            for (final (i, st) in (kEngineSteps[key] ?? const <String>[]).indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text('${i + 1}. $st', style: TextStyle(fontSize: 13, color: Colors.grey.shade900, height: 1.5)),
              ),
            if ('${detail?['code'] ?? ''}'.isNotEmpty) ...[
              _title('함수 원문 (${detail!['version']})', c),
              Container(
                key: const ValueKey('lab_code'),
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: const Color(0xFFF5F5F5), borderRadius: BorderRadius.circular(8)),
                child: SelectableText('${detail!['code']}', style: const TextStyle(fontSize: 10.5, fontFamily: 'monospace', height: 1.35)),
              ),
            ],
            const SizedBox(height: 8),
            Text('버전이 올라가면 [연구소] 탭의 "고친 내용"이 이 계산 순서에 더해지고, 함수 원문도 새 버전으로 바뀝니다.', style: none),
          ]),
          // ── 근거
          page([
            _title('번호별 근거 — 이번 회차', c),
            if (detail != null) EngineNumberTable(detail: detail!, color: c) else Text('아직 없음 — 서버가 번호를 등록할 때 함께 저장합니다.', style: none),
          ]),
          // ── 채점
          page([
            _title('실전 채점 — ${rec.$1}회차${rec.$2 == 0 ? '' : ' · 세트당 ${(rec.$3 / rec.$2).toStringAsFixed(2)}개 (우연 0.80) · 3개 이상 ${rec.$4}세트'}', c),
            if (mine.isEmpty) Text('아직 없음 — 추첨이 끝난 회차부터 쌓입니다.', style: none),
            for (final (r, g) in mine)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text('${r.round}회${g.version == null ? '' : ' (${g.version})'}: ${[for (final st in g.sets) '${st.hits.length}개${st.rank == null ? '' : '(${st.rank}등)'}'].join(' · ')}',
                    style: const TextStyle(fontSize: 13)),
              ),
            _title('되짚기 — 과거 회차에 그대로 대어 본 성적 (5세트 기준)', c),
            if (bt.length == 2) ...[
              Text('51~300회: 세트당 ${(bt[0]['avg'] as num).toStringAsFixed(3)}개 · 3개 이상 ${bt[0]['ge3']}세트 / ${bt[0]['sets']}세트', style: const TextStyle(fontSize: 13)),
              Text('301회~최신: 세트당 ${(bt[1]['avg'] as num).toStringAsFixed(3)}개 · 3개 이상 ${bt[1]['ge3']}세트 / ${bt[1]['sets']}세트', style: const TextStyle(fontSize: 13)),
              Text('우연이면 세트당 0.800개, 3개 이상은 세트의 약 2.4%입니다.', style: none),
            ] else
              Text(back, style: none),
          ]),
          // ── 연구소
          page([
            _title('연구 기록 — 조수: 제미나이 (${log.length}건)', c),
            Text('일요일마다 조수가 지난 기록을 읽고 같은 관점 안에서 고친 안을 냅니다. 두 구간 모두 지금 버전보다 좋아야 후보가 되고, '
                '후보는 실전 16회차 뒤 지금 버전 이상일 때만 새 버전이 됩니다.', style: none),
            const SizedBox(height: 8),
            if (log.isEmpty) Text('아직 없음', style: none),
            for (final e in log) _attempt(e, c),
          ]),
        ]),
      ),
    );
  }
}
