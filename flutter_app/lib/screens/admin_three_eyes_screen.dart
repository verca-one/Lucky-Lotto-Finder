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
          Text(next == null ? '이번 회차 번호 — 아직 등록 전 (월요일 공개 뒤 서버가 등록)' : '${next.round}회 번호',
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
              icon: const Icon(Icons.science_rounded, size: 18),
              label: Text('$name 연구소 — 번호 근거 · 실전 기록 · 연구 기록 ${log.length}건', style: const TextStyle(fontWeight: FontWeight.w800)),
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

/// 엔진 연구소 — 이번 회차 번호 근거 · 실전 기록(회차별) · 연구 기록(조수의 관찰 · 고친 내용 · 채점)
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
    final mine = [
      for (final r in rounds.where((r) => r.drawn))
        if (r.groups.where((g) => g.def.key == key && g.registered).firstOrNull case final g?) (r, g),
    ];
    final rec = engineRecord(rounds, key);
    return Scaffold(
      appBar: AppBar(title: Text('$name 연구소', style: const TextStyle(fontWeight: FontWeight.w800)), backgroundColor: c, foregroundColor: Colors.white),
      body: ListView(padding: const EdgeInsets.all(14), children: [
        Text(view, style: TextStyle(fontSize: 12.5, color: Colors.grey.shade800, height: 1.45)),
        _title('이번 회차 번호 근거', c),
        if (detail != null) EngineNumberTable(detail: detail!, color: c) else Text('아직 없음 — 서버가 번호를 등록할 때 함께 저장합니다.\n$back', style: TextStyle(fontSize: 12, color: Colors.grey.shade700, height: 1.45)),
        _title('실전 기록 — ${rec.$1}회차${rec.$2 == 0 ? '' : ' · 세트당 ${(rec.$3 / rec.$2).toStringAsFixed(2)}개 (우연 0.80) · 3개 이상 ${rec.$4}세트'}', c),
        if (mine.isEmpty) Text('아직 없음 — 추첨이 끝난 회차부터 쌓입니다.', style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
        for (final (r, g) in mine)
          Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: Text('${r.round}회${g.version == null ? '' : ' (${g.version})'}: ${[for (final s in g.sets) '${s.hits.length}개${s.rank == null ? '' : '(${s.rank}등)'}'].join(' · ')}',
                style: const TextStyle(fontSize: 12.5)),
          ),
        _title('연구 기록 — 조수: 제미나이 (${log.length}건)', c),
        Text('일 · 월요일에 회차마다 한 번, 조수가 지난 기록을 읽고 같은 관점 안에서 고친 안을 냅니다. 두 구간 모두 지금 버전보다 좋아야 후보가 되고, '
            '후보는 실전 16회차 뒤 지금 버전 이상일 때만 새 버전이 됩니다.',
            style: TextStyle(fontSize: 11.5, color: Colors.grey.shade700, height: 1.45)),
        const SizedBox(height: 8),
        if (log.isEmpty) Text('아직 없음', style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
        for (final e in log) _attempt(e, c),
      ]),
    );
  }
}
