// AI 부서 상태 — 제미나이를 쓰는 서버 작업들(7183 · 브리핑전담부서 · 전략기획부 · 연금 · 스피또)의 마지막 결과와
//   연구소 [새로고침] 요청(research_ai_requests)의 진행 상태. 저장본만 읽는다 (앱은 요청 insert 만).
import 'package:supabase_flutter/supabase_flutter.dart';

/// 부서 하나의 상태
class AiDeptItem {
  final String name;
  final bool ok;
  final String detail;
  final DateTime? at;
  /// 서버 몫 이름 (a7183 · review · direction · pension · speetto) — 단계별 [재시도]에 씀
  final String? part;
  const AiDeptItem(this.name, this.ok, this.detail, [this.at, this.part]);
}

/// 새로고침 요청 한 건
class AiRequest {
  final int id;
  final String status; // pending | dispatched | done
  final DateTime requestedAt;
  final DateTime? dispatchedAt, doneAt, runStartedAt, runEndedAt;
  final String? conclusion;

  /// 다시 돌릴 몫 (null = 이번 주 실패 · 빠진 것 모두)
  final String? parts;
  const AiRequest(this.id, this.status, this.requestedAt,
      {this.dispatchedAt, this.doneAt, this.conclusion, this.runStartedAt, this.runEndedAt, this.parts});

  factory AiRequest.fromRow(Map<String, dynamic> r) => AiRequest(
        (r['id'] as num).toInt(),
        '${r['status']}',
        DateTime.parse('${r['requested_at']}'),
        dispatchedAt: DateTime.tryParse('${r['dispatched_at']}'),
        doneAt: DateTime.tryParse('${r['done_at']}'),
        conclusion: r['conclusion'] as String?,
        parts: r['parts'] as String?,
        runStartedAt: DateTime.tryParse('${r['run_started_at']}'),
        runEndedAt: DateTime.tryParse('${r['run_ended_at']}'),
      );

  /// 실행 시간 — 실제 시작(없으면 서버 요청 · 접수 시각)부터 끝(실행 중이면 지금)까지
  Duration elapsed(DateTime now) {
    final from = runStartedAt ?? dispatchedAt ?? requestedAt;
    final to = runEndedAt ?? (active ? now : (doneAt ?? now));
    final d = to.difference(from);
    return d.isNegative ? Duration.zero : d;
  }

  /// '12분 30초' · '1시간 5분'
  static String fmt(Duration d) => d.inHours > 0
      ? '${d.inHours}시간 ${d.inMinutes % 60}분'
      : d.inMinutes > 0
          ? '${d.inMinutes}분 ${d.inSeconds % 60}초'
          : '${d.inSeconds}초';

  bool get active => status != 'done';
  bool get failed => status == 'done' && conclusion != 'success';

  /// 진행 막대 0~1
  double get progress => switch (status) { 'pending' => 0.15, 'dispatched' => 0.55, _ => 1.0 };

  String get stage => switch (status) {
        'pending' => '요청 접수 — 서버가 10분 안에 시작합니다',
        'dispatched' => '서버 실행 중 — 7183 → 브리핑전담부서 → 전략기획부 → 연금 · 스피또 (보통 20~40분)',
        _ => switch (conclusion) {
            'success' => '끝남 — 서버 실행 완료',
            'timeout' => '끝남 — 90분 넘게 안 끝나 기다림을 멈췄습니다',
            'dispatch_failed' => '서버 실행 요청 실패',
            final c => '끝남 — 서버 실행 ${c ?? '결과 미상'}',
          },
      };
}

/// 한 주 일정 — 일요일부터 금요일까지 (2026-12-16 사용자 지시로 다시 구성). 토요일은 추첨.
///   (요일 글자, 이름, 몫) · 화~금의 제미나이 몫은 서버 research_ai_week.py PLAN 과 같은 표 (바꾸면 같이 바꿀 것)
///   일 = 삼안엔진 조수(research-council.yml) · 월 = 번호 공개(삼안엔진 등록) · 수 = 비인기(0시) + 전략기획부
const kAiWeekPlan = <(String, String, List<String>)>[
  ('일', '삼안 조수', ['council_evolve']),
  ('월', '번호 공개', ['council_reg']),
  ('화', '제미나이 · 복기', ['a7183', 'review']),
  ('수', '비인기 · 전략', ['popularity', 'direction']),
  ('목', '스피또', ['speetto']),
  ('금', '연금', ['pension']),
];

enum AiDayState { done, failed, missed, wait }

class AiDeptStatus {
  final List<AiDeptItem> items;
  final AiRequest? request;
  /// 이번 주 몫별 결과 — true 성공 · false 실패 · null 아직 안 돎
  final Map<String, bool?> week;
  /// 다음 추첨 회차 (0 = 모름) — AI 부서의 '이번 회차 추천번호가 따른 법칙' 풀이에 씀
  final int nextRound;

  /// 아직 안 끝난 요청의 몫 — 'auto' = 전체 새로고침. 그 단계의 [재시도]는 끝날 때까지 막는다
  final Set<String> activeParts;
  const AiDeptStatus(this.items, this.request, {this.week = const {}, this.nextRound = 0, this.activeParts = const {}});

  /// 이번 주의 시작 = 일요일 0시 KST (한 주 = 일~금, 토 추첨). 토요일 20시(판매 마감) 뒤는 이미 다음 주로 본다
  static DateTime weekStart(DateTime now) {
    final k = now.toUtc().add(const Duration(hours: 9));
    final sun = DateTime.utc(k.year, k.month, k.day).subtract(Duration(days: k.weekday % 7, hours: 9)); // 이번 주 일요일 0시 KST
    return k.weekday == DateTime.saturday && k.hour >= 20 ? sun.add(const Duration(days: 7)) : sun;
  }

  /// 이번 주가 겨냥하는 추첨 회차 (달력으로 계산 — 1회 = 2002-12-07 토). 당첨번호 수집이 늦어도 지난 회차를 이번 주 것으로 읽지 않게
  static int targetRound(DateTime now) {
    final sat = weekStart(now).add(const Duration(hours: 9, days: 6)); // 그 주 토요일 (KST 날짜)
    return DateTime.utc(sat.year, sat.month, sat.day).difference(DateTime.utc(2002, 12, 7)).inDays ~/ 7 + 1;
  }

  /// 요일별 상태 (일~금) — 그날 몫은 다음 날 05:05 까지 다시 시도하므로, 다음 날 06:30 이 지나도 기록이 없으면 '안 돎'
  List<AiDayState> weekStates(DateTime now) {
    final start = weekStart(now);
    if (now.isBefore(start)) return [for (final _ in kAiWeekPlan) AiDayState.wait]; // 토 판매 마감 뒤 — 새 주 시작 전
    final passed = now.toUtc().subtract(const Duration(hours: 6, minutes: 30)).difference(start).inHours ~/ 24; // 재시도 창까지 끝난 날 수
    return [
      for (final (i, d) in kAiWeekPlan.indexed) // i = 일요일부터 며칠째
        () {
          if (d.$3.every((p) => week[p] == true)) return AiDayState.done;
          if (d.$3.any((p) => week[p] == false)) return AiDayState.failed;
          return i < passed ? AiDayState.missed : AiDayState.wait;
        }(),
    ];
  }

  /// 이번 주 끝난 날 수 / 전체 (일~금 6일)
  int weekDone(DateTime now) => weekStates(now).where((e) => e == AiDayState.done).length;

  /// 모두 정상이면 '원활'
  bool get smooth => items.every((e) => e.ok);
  List<String> get problems => [for (final e in items) if (!e.ok) '${e.name}: ${e.detail}'];

  static String _err(String? note) {
    final s = note ?? '';
    if (RegExp(r'429|RESOURCE_EXHAUSTED|quota', caseSensitive: false).hasMatch(s)) return '제미나이 하루 한도 초과';
    if (RegExp(r'timed? ?out|Timeout|응답 없음', caseSensitive: false).hasMatch(s)) return '제미나이 응답 없음 (시간 초과 — 한도 초과일 때도 이렇게 보임)';
    if (RegExp(r'503|high demand|unavailable', caseSensitive: false).hasMatch(s)) return '제미나이 서버 붐빔';
    if (s.contains('GEMINI_API_KEY')) return '제미나이 키 없음';
    return s.isEmpty ? '실패 (원인 미상)' : (s.length > 50 ? '${s.substring(0, 50)}…' : s);
  }

  /// 저장본 → 상태 (순수 함수 — 테스트 대상)
  ///   a7183: 다음 회차 7183 결과(payload: source · quota_until) · review: 다음 회차 복기(source) · runs: strategy_runs 최신순
  static AiDeptStatus fromRows({
    Map<String, dynamic>? a7183,
    Map<String, dynamic>? review,
    List<Map<String, dynamic>> runs = const [],
    Map<String, dynamic>? request,
    List<Map<String, dynamic>> requests = const [],   // 최근 요청들 (최신 먼저) — request 를 안 주면 여기서 고름
    DateTime? now,
    int nextRound = 0,
    Map<String, bool?> extra = const {}, // council_evolve · council_reg · popularity (이번 회차 등록 여부)
  }) {
    final all = [if (request != null) request, ...requests];
    final active = [for (final r in all) if (r['status'] != 'done') r];
    request = active.isNotEmpty ? active.first : (all.isEmpty ? null : all.first);   // 진행 중인 것을 먼저 보여 줌
    final items = <AiDeptItem>[];
    final since = weekStart(now ?? DateTime.now());
    final week = <String, bool?>{
      // 화요일 17시 전 대기는 아직 안 돈 것 (실패 아님)
      'a7183': a7183 == null || '${a7183['ai_error']}'.contains('화요일 17시') ? null : (a7183['source'] == 'gemini' || a7183['source'] == 'claude'),
      'review': review == null ? null : review['source'] == 'gemini',
      ...extra,
    };
    for (final (kind, part) in [('ai_direction', 'direction'), ('ai_pension', 'pension'), ('ai_speetto', 'speetto')]) {
      final mine = runs.where((x) => x['kind'] == kind && (DateTime.tryParse('${x['created_at']}')?.isBefore(since) == false));
      // 이번 주에 한 번이라도 성공했으면 성공 (금요일 재시도 포함)
      week[part] = mine.isEmpty ? null : mine.any((x) => x['status'] != 'failed');
    }
    if (a7183 == null) {
      items.add(const AiDeptItem('7183 에이전트', true, '다음 회차 실행 전', null, 'a7183'));
    } else if (a7183['source'] == 'gemini') {
      items.add(const AiDeptItem('7183 에이전트', true, '제미나이 참여', null, 'a7183'));
    } else if (a7183['source'] == 'claude') {
      items.add(const AiDeptItem('7183 에이전트', true, 'Claude 대행 (제미나이가 못 답한 주)', null, 'a7183'));
    } else if ('${a7183['ai_error']}'.contains('화요일 17시')) {
      // 요일별 뽑기 — 화요일 17시(KST) 전에는 일부러 제미나이를 부르지 않는다 (실패 아님 · 서버 research_7183.draw_note 문구)
      items.add(const AiDeptItem('7183 에이전트', true, '화요일 17시에 제미나이가 뽑음 (대기)', null, 'a7183'));
    } else {
      final until = DateTime.tryParse('${a7183['quota_until']}');
      items.add(AiDeptItem('7183 에이전트', false,
          until == null ? '제미나이 답 없음 (계산 번호만)' : '제미나이 하루 한도 초과 — ${_kst(until)} 이후 다시', null, 'a7183'));
    }
    final src = review?['source'];
    items.add(review == null
        ? const AiDeptItem('AI 브리핑전담부서', true, '다음 회차 복기 전', null, 'review')
        : src == 'gemini'
            ? const AiDeptItem('AI 브리핑전담부서', true, '제미나이 복기', null, 'review')
            : AiDeptItem('AI 브리핑전담부서', false, '제미나이 실패로 기본 규칙 복기 (${_err(review['ai_error'] as String?)})', null, 'review'));
    for (final (kind, name, part) in [
      ('ai_direction', 'AI 전략기획부', 'direction'), ('ai_pension', '연금 추리', 'pension'), ('ai_speetto', '스피또 추리', 'speetto')
    ]) {
      final r = runs.where((x) => x['kind'] == kind).firstOrNull;
      final at = DateTime.tryParse('${r?['created_at']}');
      if (r == null) {
        items.add(AiDeptItem(name, true, '기록 없음', null, part));
      } else if (r['status'] == 'failed') {
        items.add(AiDeptItem(name, false, _err(r['note'] as String?), at, part));
      } else {
        items.add(AiDeptItem(name, true, r['status'] == 'skipped' ? '이번엔 건너뜀' : '${r['model'] ?? ''}'.contains('claude') ? 'Claude 대행 (이번 주만)' : '정상', at, part));
      }
    }
    return AiDeptStatus(items, request == null ? null : AiRequest.fromRow(request), week: week, nextRound: nextRound,
        activeParts: {for (final r in active) '${r['parts'] ?? 'auto'}'});
  }

  static String _kst(DateTime t) {
    final k = t.toUtc().add(const Duration(hours: 9));
    return '${k.month}/${k.day} ${k.hour.toString().padLeft(2, '0')}:${k.minute.toString().padLeft(2, '0')}';
  }

  static String kst(DateTime t) => _kst(t);

  static Future<AiDeptStatus> load() async {
    final db = Supabase.instance.client;
    final next = targetRound(DateTime.now()); // 이번 주가 겨냥하는 회차 (달력 기준)
    // 일 삼안 조수 · 월 번호 공개 · 수 비인기 — 이번 회차 기록이 있는지
    Future<bool?> has(String table, String col, String pattern, int need) async {
      try {
        final r = await db.from(table).select('target_round').like(col, pattern).eq('target_round', next).limit(need);
        return (r as List).length >= need ? true : null;
      } catch (_) {
        return null;
      }
    }

    final extra = {
      'council_evolve': await has('research_results', 'research_type', 'council_evolve', 3),
      'council_reg': await has('research_predictions', 'algorithm', 'council_%', 3),
      'popularity': await has('research_predictions', 'algorithm', 'popularity_pick', 1),
    };
    final a = await db.from('research_results').select('payload->>source,payload->>quota_until,payload->>ai_error')
        .eq('research_type', 'agent_7183').eq('target_round', next).order('created_at', ascending: false).limit(1);
    final rv = await db.from('research_results').select('payload->>source,payload->>ai_error')
        .eq('research_type', 'set_review').eq('model_version', 'sr-1.0').eq('target_round', next).limit(1);
    final runs = await db.from('strategy_runs').select('kind,status,note,created_at,model:stats->>model')
        .inFilter('kind', ['ai_direction', 'ai_pension', 'ai_speetto']).order('created_at', ascending: false).limit(30);
    List req = const [];
    try {
      req = await db.from('research_ai_requests').select().order('id', ascending: false).limit(10);
    } catch (_) {} // 표가 아직 없으면(SQL 미실행) 요청 없음으로
    return fromRows(
      nextRound: next,
      extra: extra,
      a7183: (a as List).isEmpty ? null : Map<String, dynamic>.from(a.first),
      review: (rv as List).isEmpty ? null : Map<String, dynamic>.from(rv.first),
      runs: [for (final r in runs as List) Map<String, dynamic>.from(r)],
      requests: [for (final r in req) Map<String, dynamic>.from(r)],
    );
  }

  /// [새로고침] — 서버가 제미나이 작업 전체를 다시 돌리도록 요청 1행
  ///   part 를 주면 그 단계만 (단계별 [재시도])
  static Future<void> requestRefresh([String? part]) =>
      Supabase.instance.client.from('research_ai_requests').insert({if (part != null) 'parts': part});
}
