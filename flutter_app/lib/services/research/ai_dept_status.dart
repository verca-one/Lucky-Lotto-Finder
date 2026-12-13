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

/// 제미나이 요일 나눠 돌리기 — 서버 research_ai_week.py PLAN 과 같은 표 (바꾸면 같이 바꿀 것)
///   (요일 글자, 이름, 몫) · 연금은 목요일 추첨 · 발표 뒤 금요일 (2026-12-05) · 월요일은 자동 실행 없음
const kAiWeekPlan = <(String, String, List<String>)>[
  ('화', '7183 · 복기', ['a7183', 'review']),
  ('수', '전략기획부', ['direction']),
  ('목', '스피또 추리', ['speetto']),
  ('금', '연금 추리', ['pension']),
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

  /// 이번 주 월요일 0시 KST — 토요일 20시(추첨 마감) 뒤 · 일요일은 이미 다음 회차 주로 본다 (2026-12-06 사용자 지시: 토요일 지나면 지난주 것은 닫기)
  static DateTime weekStart(DateTime now) {
    final k = now.toUtc().add(const Duration(hours: 9));
    final mon = DateTime.utc(k.year, k.month, k.day).subtract(Duration(days: k.weekday - 1, hours: 9));
    final next = k.weekday == DateTime.sunday || (k.weekday == DateTime.saturday && k.hour >= 20);
    return next ? mon.add(const Duration(days: 7)) : mon;
  }

  /// 요일별 상태 (월~금) — 17:05 부터 2시간마다 다음 날 05:05 까지 시도하므로, 다음 날 06:30 이 지나도 기록이 없으면 '안 돎'
  List<AiDayState> weekStates(DateTime now) {
    final k = now.toUtc().add(const Duration(hours: 9));
    // 재시도 창까지 끝난 요일 수 (서버 plan_day 와 같은 기준) — 새 주가 아직 안 시작했으면(토 추첨 뒤 · 일) 0
    final passed = now.isBefore(weekStart(now)) ? 0 : k.subtract(const Duration(hours: 6, minutes: 30)).weekday - 1;
    // 토 추첨 뒤 · 일요일 — 당첨번호 수집 전이면 지난 회차 7183 결과가 '다음 회차'로 읽혀 화요일이 완료로 보였다 (2026-12-13)
    if (now.isBefore(weekStart(now))) return [for (final _ in kAiWeekPlan) AiDayState.wait];
    return [
      for (final d in kAiWeekPlan)
        () {
          final i = '월화수목금'.indexOf(d.$1); // 요일 (월 = 0)
          final parts = d.$3;
          if (parts.every((p) => week[p] == true)) return AiDayState.done;
          if (parts.any((p) => week[p] == false)) return AiDayState.failed;
          // 토 추첨 뒤 · 일요일엔 7183 · 복기 몫이 새 회차 것으로 바뀌어 비어 보임 → '안 돎'이 아니라 예정
          if (d.$3.contains('a7183') && k.weekday >= 6) return AiDayState.wait;
          return i < passed ? AiDayState.missed : AiDayState.wait;
        }(),
    ];
  }

  /// 이번 주 끝난 몫 수 / 전체 (화~금 4일)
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
    final w = await db.from('lotto_winning_numbers').select('round').order('round', ascending: false).limit(1);
    final next = (w as List).isEmpty ? 0 : (w.first['round'] as num).toInt() + 1;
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
