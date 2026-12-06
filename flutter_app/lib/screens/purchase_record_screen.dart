// 나의 번호 › 구입 기록 — 추가 화면(판매점 · 회차 · 번호) · 판매점 고르기(근처 · 검색 · 즐겨찾기) · 기록 목록(자동 당첨 확인)
//   판매점 상세 팝업의 [여기서 산 번호 기록]으로 열면 판매점이 미리 정해진다.
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/lottery_store.dart';
import '../models/lotto_winning_number.dart';
import '../models/pension_winning_number.dart';
import '../services/favorites_notifier.dart';
import '../services/ball_ocr.dart';
import '../services/purchase_records.dart';
import '../services/research/briefing_hit_check.dart' show lottoRank;
import '../services/supabase_service.dart';
import '../widgets/winning_number_boxes.dart' show numberBall, lottoRangeColor;
import 'lotto_qr_scan_screen.dart';

const _c = Color(0xFF1565C0);
const _pc = Color(0xFF6A1B9A); // 연금

/// 한 줄 자동 채우기 — 고른 번호는 그대로, 빈 칸은 겹치지 않는 1~45 (반자동 · 모두 비면 자동), 정렬 (순수 함수)
List<int> autoFill(List<int?> row, [Random? rnd]) {
  final picked = row.whereType<int>().toSet();
  final rest = [for (var n = 1; n <= 45; n++) if (!picked.contains(n)) n]..shuffle(rnd ?? Random());
  return [...picked, ...rest.take(6 - picked.length)]..sort();
}

/// 한 줄 글자 → 번호 6칸 (순수 함수). 숫자 말고는 모두 띄어쓰기로 봄 ('3 17,40' 가능)
///   ok=false: 1~45 밖 · 7개 이상 · 같은 번호 두 번
(List<int?>, bool) parseNumberLine(String t) {
  final nums = [for (final m in RegExp(r'\d+').allMatches(t)) int.parse(m.group(0)!)];
  final ok = nums.length <= 6 && nums.every((n) => n >= 1 && n <= 45) && nums.toSet().length == nums.length;
  final row = List<int?>.filled(6, null);
  for (var i = 0; i < nums.length && i < 6; i++) {
    row[i] = nums[i];
  }
  return (row, ok);
}

/// 게임 줄 이름 A B C … (E 뒤로도 F G …)
String rowLabel(int i) => String.fromCharCode(65 + i);

/// 구입 기록 추가 — 저장하면 true
///   [manual] = 번호 직접 입력 (판매점 없이 그냥 구입 번호 · 1~45 번호판)
///   [existing] = 이미 있는 기록에 번호 추가 (판매점 · 회차 · 번호가 채워진 채 열리고, 저장하면 그 기록을 고침)
Future<bool> openPurchaseRecord(BuildContext context,
        {LotteryStore? store, bool startQr = false, bool manual = false, PurchaseRecord? existing}) async =>
    await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => PurchaseRecordScreen(store: store, startQr: startQr, manual: manual, existing: existing),
      ),
    ) ==
    true;

const kManualColor = Color(0xFFEF6C00);

class PurchaseRecordScreen extends StatefulWidget {
  final LotteryStore? store;
  final bool startQr; // 열자마자 QR 카메라
  final bool manual; // 번호 직접 입력 (판매점 없음)
  final PurchaseRecord? existing; // 번호 추가할 기존 기록
  final int? round; // 처음 회차 (없으면 다음 추첨 회차를 읽어 옴 · 테스트용)
  const PurchaseRecordScreen({super.key, this.store, this.startQr = false, this.manual = false, this.existing, this.round});
  @override
  State<PurchaseRecordScreen> createState() => _PurchaseRecordScreenState();
}

class _PurchaseRecordScreenState extends State<PurchaseRecordScreen> {
  LotteryStore? _store;
  late bool _manual = widget.manual; // 탭: 0 = QR · 판매점, 1 = 직접 입력 (2026-12-05 목록 머리의 [직접 입력] 버튼을 탭으로)
  int? _round;
  final _games = <List<int>>[];
  // 직접 입력 — A~E 다섯 줄 × 6칸 (1~45 드롭다운). 안 고른 칸은 저장할 때 자동(반자동 · 빈 줄은 자동), 줄 안 중복이면 저장 막음
  final _rows = List.generate(5, (_) => List<int?>.filled(6, null));

  final _texts = List.generate(5, (_) => TextEditingController()); // 줄마다 '3 17 40 …' 입력 · [줄 추가]로 늘어남
  final _bad = List<bool>.filled(5, false, growable: true);

  void _addRow() => setState(() {
        _rows.add(List<int?>.filled(6, null));
        _texts.add(TextEditingController());
        _bad.add(false);
      });
  bool get _manualBad => _bad.contains(true);
  // 줄마다 저장 — 한 화면에서 저장한 줄은 기록 한 장(_manualId)에 모임
  String? _manualId;
  DateTime? _manualAt;
  final _savedGame = <int, List<int>>{};
  final _savedText = <int, String>{}; // 저장할 때 글자 — 바꾸면 다시 저장 가능
  bool _rowSaved(int r) => _savedText[r] == _texts[r].text;
  bool _rowCanSave(int r) => _round != null && _texts[r].text.trim().isNotEmpty && !_bad[r] && !_rowSaved(r);

  Future<void> _writeManual() async {
    _manualId ??= DateTime.now().microsecondsSinceEpoch.toString();
    _manualAt ??= DateTime.now();
    final s = _store;
    await PurchaseRecords.remove(_manualId!);
    await PurchaseRecords.add(PurchaseRecord(
      id: _manualId!,
      storeCode: s?.dhlotteryCode ?? '',
      storeName: s?.storeName ?? '',
      storeAddress: s?.address ?? '',
      round: _round!,
      games: [for (final k in _savedGame.keys.toList()..sort()) _savedGame[k]!],
      createdAt: _manualAt!,
    ));
    await _favStore();
  }

  void _markSaved(int r) {
    _savedGame[r] = autoFill(_rows[r]);
    _savedText[r] = _texts[r].text;
  }

  Future<void> _saveRow(int r) async {
    if (!_rowCanSave(r) || _round == null) return;
    _markSaved(r);
    await _writeManual();
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        duration: const Duration(seconds: 1), content: Text('${rowLabel(r)}줄 저장 — ${_savedGame[r]!.join(' ')}')));
  }

  /// 완료 — 아직 저장 안 한 정상 줄도 저장하고 닫음
  Future<void> _finishManual() async {
    final rest = [for (var r = 0; r < _texts.length; r++) if (_rowCanSave(r)) r];
    for (final r in rest) {
      _markSaved(r);
    }
    if (rest.isNotEmpty && _round != null) await _writeManual();
    if (!mounted) return;
    if (_savedGame.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$_round회 · ${_savedGame.length}게임 기록했습니다')));
    }
    Navigator.pop(context, _manualId != null);
  }

  void _typed(int r, String t) {
    final (row, ok) = parseNumberLine(t);
    setState(() {
      _rows[r] = row;
      _bad[r] = !ok;
    });
  }

  @override
  void dispose() {
    for (final c in _texts) {
      c.dispose();
    }
    super.dispose();
  }
  List<List<int>> _manualGames() => [for (final r in _rows) autoFill(r)];
  List<(List<int>, String)> _saved = const []; // 저장한 번호 (번호, 저장 날짜)

  @override
  void initState() {
    super.initState();
    _store = widget.store;
    _round = widget.round;
    final e = widget.existing;
    if (e != null) {
      if (e.storeCode.isNotEmpty) {
        _store = LotteryStore.fromJson({'dhlottery_code': e.storeCode, 'store_name': e.storeName, 'address': e.storeAddress,
          'region': '', 'lottery_type': 'lotto', 'round': e.round, 'prize_tier': ''});
      }
      _round = e.round;
      _games.addAll(e.games);
    }
    _init();
    if (widget.startQr) WidgetsBinding.instance.addPostFrameCallback((_) => _scan());
  }

  Future<void> _init() async {
    final latest = await SupabaseService.getLatestNumbersRound('lotto');
    final prefs = await SharedPreferences.getInstance();
    final saved = <(List<int>, String)>[];
    for (final s in prefs.getStringList('my_lotto_numbers') ?? const <String>[]) {
      try {
        final m = jsonDecode(s) as Map<String, dynamic>;
        final d = DateTime.tryParse('${m['date']}');
        saved.add(([for (final n in m['numbers'] as List) (n as num).toInt()]..sort(), d == null ? '' : '${d.month}/${d.day}'));
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      _round ??= latest == null ? null : latest + 1; // 다음 추첨 회차 (QR 이 있으면 QR 회차)
      _saved = saved.reversed.toList();
    });
  }

  Future<void> _scan() async {
    final r = await Navigator.push<(int, List<List<int>>, bool)>(context, MaterialPageRoute(builder: (_) => const LottoQrScanScreen()));
    if (r == null || !mounted) return;
    if (r.$3) return _savePension(r.$1, r.$2);
    setState(() {
      _round = r.$1;
      _games
        ..clear()
        ..addAll(r.$2);
    });
  }

  void _addGame(List<int> g) {
    if (_games.length >= 5) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('한 장에 최대 5게임입니다')));
      return;
    }
    setState(() => _games.add([...g]));
  }

  /// 번호 직접 입력 — 1~45 번호판에서 최대 6개 고르기 (모자란 칸은 자동), 한 게임 추가
  /// 사진에서 공 모양 번호 읽기 — 카메라로 찍거나 앨범 사진 (폰 안에서만 읽음)
  Future<void> _ballPhoto() async {
    final src = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(key: const ValueKey('ball_photo_camera'), leading: const Icon(Icons.photo_camera_rounded), title: const Text('카메라로 찍기'),
              onTap: () => Navigator.pop(c, ImageSource.camera)),
          ListTile(key: const ValueKey('ball_photo_gallery'), leading: const Icon(Icons.photo_library_rounded), title: const Text('사진 올리기 (앨범 · 캡처 화면)'),
              onTap: () => Navigator.pop(c, ImageSource.gallery)),
        ]),
      ),
    );
    if (src == null || !mounted) return;
    final f = await ImagePicker().pickImage(source: src, maxWidth: 2000);
    if (f == null || !mounted) return;
    List<List<int>> got;
    try {
      got = await readBallsFromImage(f.path);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('번호를 읽지 못했습니다 ($e)')));
      return;
    }
    if (!mounted) return;
    final room = 5 - _games.length;
    final add = [for (final g in got) if (!_games.any((x) => x.join(',') == g.join(','))) g].take(room).toList();
    setState(() => _games.addAll(add));
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(got.isEmpty
            ? '공 모양 번호 줄을 찾지 못했습니다 — 공 6개가 한 줄로 보이게 찍어 주세요'
            : '공 번호 ${got.length}줄 읽음 · ${add.length}게임 추가${got.length > add.length ? ' (한 장 최대 5게임 · 같은 번호 제외)' : ''}')));
  }

  Future<void> _manualGame() async {
    if (_games.length >= 5) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('한 장에 최대 5게임입니다')));
      return;
    }
    final picked = <int>{};
    final g = await showModalBottomSheet<List<int>>(
      context: context,
      isScrollControlled: true,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('번호 직접 입력 — ${picked.length}/6', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
              Text('6개를 다 안 고르면 나머지는 자동으로 채웁니다', style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
              const SizedBox(height: 12),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (var n = 1; n <= 45; n++)
                  InkWell(
                    key: ValueKey('manual_pick_$n'),
                    customBorder: const CircleBorder(),
                    onTap: () => set(() => picked.contains(n) ? picked.remove(n) : picked.length < 6 ? picked.add(n) : null),
                    child: picked.contains(n)
                        ? numberBall('$n', lottoRangeColor(n), size: 38, fontSize: 13)
                        : Container(
                            width: 38, height: 38, alignment: Alignment.center,
                            decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.grey.shade300)),
                            child: Text('$n', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Colors.grey.shade700)),
                          ),
                  ),
              ]),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  key: const ValueKey('manual_pick_add'),
                  style: FilledButton.styleFrom(backgroundColor: kManualColor, padding: const EdgeInsets.symmetric(vertical: 13)),
                  onPressed: () => Navigator.pop(c, autoFill([...picked])),
                  child: Text(picked.length == 6 ? '이 번호로 추가' : picked.isEmpty ? '자동으로 한 게임 추가' : '나머지 자동으로 채워 추가',
                      style: const TextStyle(fontWeight: FontWeight.w900)),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
    if (g != null && mounted) _addGame(g);
  }

  Future<void> _pickStore() async {
    final s = await showStorePicker(context);
    if (s != null && mounted) setState(() => _store = s);
  }

  /// 연금 용지 — 고칠 것 없이 바로 따로 저장 (판매점을 골라 둔 채 찍었으면 그 판매점)
  Future<void> _savePension(int round, List<List<int>> games) async {
    final s = _store;
    await PurchaseRecords.add(PurchaseRecord(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      storeCode: s?.dhlotteryCode ?? '', storeName: s?.storeName ?? '', storeAddress: s?.address ?? '',
      round: round, games: games, createdAt: DateTime.now(), kind: 'pension',
    ));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('연금 $round회 · ${games.length}장 기록했습니다')));
    Navigator.pop(context, true);
  }

  Future<void> _save() async {
    final games = _manual ? _manualGames() : _games; // 직접 입력은 여기서 빈 칸 자동
    final s = _store;
    final e = widget.existing;
    if (e != null) await PurchaseRecords.remove(e.id); // 번호 추가 — 같은 기록을 고침 (id · 기록 시각 유지)
    await PurchaseRecords.add(
      PurchaseRecord(
        id: e?.id ?? DateTime.now().microsecondsSinceEpoch.toString(),
        storeCode: s?.dhlotteryCode ?? '',
        storeName: s?.storeName ?? '',
        storeAddress: s?.address ?? '',
        round: _round!,
        games: games,
        createdAt: e?.createdAt ?? DateTime.now(),
      ),
    );
    final faved = await _favStore();
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('$_round회${s == null ? '' : ' · ${s.storeName}'} · ${games.length}게임 기록했습니다${faved ? ' · 즐겨찾기에 추가' : ''}')));
    Navigator.pop(context, true);
  }

  /// 판매점에서 산 번호는 즐겨찾기 판매점 카드 안에 모아 보이므로 그 판매점을 즐겨찾기에 넣음 (어느 메뉴에서 찍었든). 새로 넣었으면 true
  Future<bool> _favStore() async {
    final s = _store;
    if (s == null || s.dhlotteryCode.isEmpty) return false;
    final prefs = await SharedPreferences.getInstance();
    final favs = prefs.getStringList('favorite_stores') ?? <String>[];
    if (favs.contains(s.dhlotteryCode)) return false;
    await prefs.setStringList('favorite_stores', [...favs, s.dhlotteryCode]);
    notifyFavoritesChanged();
    return true;
  }

  Widget _section(String t, {Widget? trailing}) => Padding(
    padding: const EdgeInsets.only(top: 18, bottom: 8),
    child: Row(
      children: [
        Expanded(
          child: Text(t, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
        ),
        ?trailing,
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final n = _manual ? 5 : _games.length;
    // 구입 기록은 판매점만 골라도(번호 없이) · 번호만 넣어도(판매점 없이, 2026-12-05) 저장
    final ok = _round != null && (_manual ? !_manualBad : (_store != null || _games.isNotEmpty));
    // 직접 입력: 줄마다 이미 저장됐을 수 있으니 뒤로 가도 저장했으면 true (부른 화면이 목록을 다시 읽게)
    return DefaultTabController(
      length: 2,
      initialIndex: widget.manual ? 1 : 0,
      child: PopScope(
      canPop: !_manual,
      onPopInvokedWithResult: (did, _) {
        if (!did) Navigator.pop(context, _manualId != null);
      },
      child: Scaffold(
      appBar: AppBar(
        title: Text(_manual ? (_store == null ? '번호 직접 입력' : '직접 입력 · ${_store!.storeName}') : widget.existing != null ? '번호 추가' : '구입 기록',
            style: const TextStyle(fontWeight: FontWeight.w800)),
        backgroundColor: _manual ? kManualColor : _c,
        foregroundColor: Colors.white,
        bottom: widget.existing != null
            ? null
            : TabBar(
                key: const ValueKey('purchase_tabs'),
                onTap: (i) => setState(() => _manual = i == 1),
                labelColor: Colors.white,
                unselectedLabelColor: Colors.white70,
                indicatorColor: Colors.white,
                labelStyle: const TextStyle(fontWeight: FontWeight.w900),
                tabs: const [Tab(text: 'QR · 판매점'), Tab(key: ValueKey('purchase_tab_manual'), text: '직접 입력')],
              ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton(
            key: const ValueKey('purchase_save'),
            style: FilledButton.styleFrom(
              backgroundColor: _manual ? kManualColor : _c,
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            onPressed: ok ? (_manual ? _finishManual : _save) : null,
            child: Text(
              ok
                  ? _manual
                      ? '완료 — 저장 ${_savedGame.length}게임${List.generate(_texts.length, _rowCanSave).contains(true) ? ' · 안 누른 줄도 저장' : ''}'
                      : '저장 — $_round회 ${n == 0 ? '판매점만 (번호 없이)' : '$n게임${_store == null ? ' (판매점 없이)' : ''}'}'
                  : _manual
                  ? '빨간 줄의 번호를 고쳐 주세요 (1~45 · 6개 · 겹침 없이)'
                  : '판매점이나 번호를 넣어 주세요',
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
            ),
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [
          if (!_manual) ...[
            _section('어디서 샀나요'),
            InkWell(
              key: const ValueKey('purchase_store'),
              onTap: _pickStore,
              borderRadius: BorderRadius.circular(12),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: _c.withValues(alpha: 0.3)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.storefront_rounded, color: _c),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _store == null
                          ? const Text(
                              '판매점 고르기 (근처 · 검색 · 즐겨찾기)',
                              style: TextStyle(fontWeight: FontWeight.w700, color: _c),
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(_store!.storeName, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
                                Text(
                                  _store!.address,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 11.5, color: Colors.grey.shade600),
                                ),
                              ],
                            ),
                    ),
                    Text(_store == null ? '' : '바꾸기', style: const TextStyle(fontSize: 12, color: _c)),
                  ],
                ),
              ),
            ),
            _section('어떤 번호를 샀나요 (최대 5게임)'),
          ],
          if (_manual) ...[
            _section('번호 쓰기 — 띄어 쓰면 번호공으로 (안 쓴 칸은 저장할 때 자동)'),
            for (var r = 0; r < _texts.length; r++)
              Container(
                key: ValueKey('manual_row_$r'),
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.fromLTRB(8, 4, 4, 6),
                decoration: BoxDecoration(
                  color: kManualColor.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: _bad[r] ? Colors.red : _rowSaved(r) ? Colors.green : Colors.transparent, width: _rowSaved(r) ? 1.6 : 1),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    SizedBox(width: 18, child: Text(rowLabel(r), style: const TextStyle(fontWeight: FontWeight.w900, color: kManualColor))),
                    Expanded(
                      child: TextField(
                        key: ValueKey('manual_text_$r'),
                        controller: _texts[r],
                        keyboardType: TextInputType.text, // 숫자 자판엔 띄어쓰기가 없어서
                        textInputAction: r < _texts.length - 1 ? TextInputAction.next : TextInputAction.done,
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, letterSpacing: 1),
                        decoration: InputDecoration(
                          isDense: true,
                          border: InputBorder.none,
                          hintText: '예: 3 17 25 33 40 45',
                          hintStyle: TextStyle(color: Colors.grey.shade400, fontWeight: FontWeight.w500),
                          errorText: _bad[r] ? '1~45 · 6개까지 · 겹치지 않게' : null,
                        ),
                        onChanged: (t) => _typed(r, t),
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: '이 줄 지우기',
                      onPressed: _texts[r].text.isEmpty ? null : () {
                        _texts[r].clear();
                        _typed(r, '');
                      },
                      icon: Icon(Icons.close_rounded, size: 18, color: Colors.grey.shade500),
                    ),
                    // 이 줄 저장 — 오류 · 빈 줄은 막힘
                    FilledButton(
                      key: ValueKey('manual_save_$r'),
                      style: FilledButton.styleFrom(
                        backgroundColor: _rowSaved(r) ? Colors.green : kManualColor,
                        disabledBackgroundColor: _rowSaved(r) ? Colors.green : Colors.grey.shade300,
                        disabledForegroundColor: Colors.white,
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        minimumSize: const Size(56, 36),
                      ),
                      onPressed: _rowCanSave(r) ? () => _saveRow(r) : null,
                      child: Text(_rowSaved(r) ? '저장됨' : '저장', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w900)),
                    ),
                  ]),
                  Padding(
                    padding: const EdgeInsets.only(left: 18),
                    child: Row(children: [
                      for (final n in _rows[r])
                        Padding(
                          padding: const EdgeInsets.only(right: 4),
                          child: n == null
                              ? Container(
                                  width: 28, height: 28,
                                  decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.grey.shade300)),
                                  alignment: Alignment.center,
                                  child: Text('자동', style: TextStyle(fontSize: 8.5, color: Colors.grey.shade400)),
                                )
                              : numberBall('$n', n >= 1 && n <= 45 ? lottoRangeColor(n) : Colors.red, size: 28, fontSize: 11.5),
                        ),
                    ]),
                  ),
                ]),
              ),
            // 마지막 줄 아래 가운데 — 줄 추가
            Center(
              child: OutlinedButton.icon(
                key: const ValueKey('manual_add_row'),
                style: OutlinedButton.styleFrom(foregroundColor: kManualColor, side: const BorderSide(color: kManualColor)),
                onPressed: _addRow,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: Text('${rowLabel(_texts.length)}줄 추가', style: const TextStyle(fontWeight: FontWeight.w900)),
              ),
            ),
            const SizedBox(height: 10),
          ] else ...[
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                key: const ValueKey('purchase_qr'),
                style: FilledButton.styleFrom(backgroundColor: Colors.black87, padding: const EdgeInsets.symmetric(vertical: 12)),
                onPressed: _scan,
                icon: const Icon(Icons.qr_code_scanner_rounded),
                label: const Text('로또 용지 QR로 찍기 (회차 · 번호 자동)', style: TextStyle(fontWeight: FontWeight.w900)),
              ),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<int>(
              key: const ValueKey('purchase_saved'),
              isExpanded: true,
              decoration: const InputDecoration(labelText: '저장한 번호 불러오기', border: OutlineInputBorder(), isDense: true),
              items: [
                for (final (i, s) in _saved.indexed)
                  DropdownMenuItem(value: i, child: Text('${s.$1.join('  ')}${s.$2.isEmpty ? '' : '   (${s.$2})'}')),
              ],
              onChanged: _saved.isEmpty ? null : (i) => i == null ? null : _addGame(_saved[i].$1),
              hint: Text(_saved.isEmpty ? '저장한 번호가 없습니다' : '골라서 한 게임씩 추가'),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                key: const ValueKey('purchase_manual'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: kManualColor,
                  side: const BorderSide(color: kManualColor),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
                onPressed: _manualGame,
                icon: const Icon(Icons.edit_rounded),
                label: const Text('번호 직접 입력 (한 게임씩)', style: TextStyle(fontWeight: FontWeight.w900)),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                key: const ValueKey('purchase_ball_photo'),
                style: OutlinedButton.styleFrom(foregroundColor: _c, side: const BorderSide(color: _c), padding: const EdgeInsets.symmetric(vertical: 12)),
                onPressed: _ballPhoto,
                icon: const Icon(Icons.image_search_rounded),
                label: const Text('사진에서 번호 읽기 (공 모양 번호만)', style: TextStyle(fontWeight: FontWeight.w900)),
              ),
            ),
            const SizedBox(height: 10),
          ],
          for (final (i, g) in _games.indexed)
            Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(color: _c.withValues(alpha: 0.05), borderRadius: BorderRadius.circular(10)),
              child: Row(
                children: [
                  SizedBox(
                    width: 20,
                    child: Text(
                      '${'ABCDE'[i]}',
                      style: const TextStyle(fontWeight: FontWeight.w900, color: _c),
                    ),
                  ),
                  Expanded(
                    child: Wrap(spacing: 5, children: [for (final n in g) numberBall('$n', lottoRangeColor(n), size: 30, fontSize: 12)]),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: () => setState(() => _games.removeAt(i)),
                    icon: Icon(Icons.close_rounded, color: Colors.grey.shade500),
                  ),
                ],
              ),
            ),
        ],
      ),
    )));
  }
}

/// 판매점 고르기 — 근처 · 검색 · 즐겨찾기 (로또 판매점)
Future<LotteryStore?> showStorePicker(BuildContext context) => showModalBottomSheet<LotteryStore>(
  context: context,
  isScrollControlled: true,
  builder: (_) => const FractionallySizedBox(heightFactor: 0.85, child: _StorePicker()),
);

class _StorePicker extends StatefulWidget {
  const _StorePicker();
  @override
  State<_StorePicker> createState() => _StorePickerState();
}

class _StorePickerState extends State<_StorePicker> {
  late final Future<List<(LotteryStore, double?)>> _near = _loadNear();
  late final Future<List<(LotteryStore, double?)>> _fav = _loadFav();
  Future<List<(LotteryStore, double?)>>? _search;

  static Future<List<(LotteryStore, double?)>> _loadNear() async {
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
    if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
      throw '위치 권한이 없어 근처 판매점을 찾을 수 없습니다 — 검색이나 즐겨찾기에서 골라 주세요';
    }
    final p = await Geolocator.getCurrentPosition(desiredAccuracy: LocationAccuracy.medium, timeLimit: const Duration(seconds: 12));
    final stores = await SupabaseService.getNearbyStores(latitude: p.latitude, longitude: p.longitude, radiusKm: 2, lotteryType: 'lotto');
    final out = [
      for (final s in stores)
        if (s.latitude != null && s.longitude != null) (s, Geolocator.distanceBetween(p.latitude, p.longitude, s.latitude!, s.longitude!)),
    ]..sort((a, b) => a.$2.compareTo(b.$2));
    return out.take(40).toList();
  }

  static Future<List<(LotteryStore, double?)>> _loadFav() async {
    final prefs = await SharedPreferences.getInstance();
    final codes = prefs.getStringList('favorite_stores') ?? const <String>[];
    return [
      for (final s in await SupabaseService.getStoresByCodes(codes))
        if (s.lotteryType == 'lotto') (s, null),
    ];
  }

  static Future<List<(LotteryStore, double?)>> _find(String q) async {
    final rows = await Supabase.instance.client
        .from('lottery_stores')
        .select()
        .eq('lottery_type', 'lotto')
        .ilike('store_name', '%$q%')
        .limit(40);
    return [for (final r in rows as List) (LotteryStore.fromJson(r as Map<String, dynamic>), null)];
  }

  Widget _list(Future<List<(LotteryStore, double?)>>? f, String empty) => f == null
      ? Center(
          child: Text(empty, style: TextStyle(color: Colors.grey.shade600)),
        )
      : FutureBuilder<List<(LotteryStore, double?)>>(
          future: f,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
            if (snap.hasError) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text('${snap.error}', textAlign: TextAlign.center),
                ),
              );
            }
            final l = snap.data ?? const [];
            if (l.isEmpty)
              return Center(
                child: Text(empty, style: TextStyle(color: Colors.grey.shade600)),
              );
            return ListView.separated(
              itemCount: l.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, i) {
                final (s, d) = l[i];
                return ListTile(
                  key: ValueKey('pick_store_${s.dhlotteryCode}'),
                  title: Text(s.storeName, style: const TextStyle(fontWeight: FontWeight.w800)),
                  subtitle: Text(s.address, maxLines: 1, overflow: TextOverflow.ellipsis),
                  trailing: d == null ? null : Text(d < 1000 ? '${d.round()}m' : '${(d / 1000).toStringAsFixed(1)}km'),
                  onTap: () => Navigator.pop(context, s),
                );
              },
            );
          },
        );

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 3,
    child: Column(
      children: [
        const SizedBox(height: 8),
        const Text('구입한 판매점 고르기', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
        const TabBar(
          labelColor: _c,
          indicatorColor: _c,
          tabs: [
            Tab(text: '근처'),
            Tab(text: '검색'),
            Tab(text: '즐겨찾기'),
          ],
        ),
        Expanded(
          child: TabBarView(
            children: [
              _list(_near, '2km 안에 로또 판매점이 없습니다'),
              Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: TextField(
                      key: const ValueKey('pick_store_search'),
                      textInputAction: TextInputAction.search,
                      decoration: const InputDecoration(
                        hintText: '판매점 이름',
                        prefixIcon: Icon(Icons.search),
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      onSubmitted: (q) => setState(() {
                        _search = q.trim().length < 2 ? null : _find(q.trim());
                      }),
                    ),
                  ),
                  Expanded(child: _list(_search, '두 글자 이상 입력 후 검색')),
                ],
              ),
              _list(_fav, '즐겨찾기한 로또 판매점이 없습니다'),
            ],
          ),
        ),
      ],
    ),
  );
}

/// 나의 번호 › 구입 기록 목록 — 그 회차 당첨번호가 있으면 자동으로 맞춰 봄
class PurchaseRecordsSection extends StatefulWidget {
  final Future<List<PurchaseRecord>> Function()? loader;
  final Future<LottoWinningNumber?> Function(int round)? winLoader;
  final Future<PensionWinningNumber?> Function(int round)? pensionWinLoader;
  final ValueChanged<bool>? onWin; // 최근 추첨 회차에 당첨된 기록이 있으면 true
  final bool Function(PurchaseRecord)? where; // 이 기록만 보여 줌 (즐겨찾기: 판매점별로 나눔)
  final bool listOnly; // 판매점 카드 안 — 제목 · 버튼 없이 목록만, 없으면 아무것도 안 그림
  const PurchaseRecordsSection({super.key, this.loader, this.winLoader, this.pensionWinLoader, this.onWin, this.where, this.listOnly = false});
  @override
  State<PurchaseRecordsSection> createState() => _PurchaseRecordsSectionState();
}

class _PurchaseRecordsSectionState extends State<PurchaseRecordsSection> {
  List<PurchaseRecord>? _records;
  final _wins = <int, LottoWinningNumber?>{};
  final _pwins = <int, PensionWinningNumber?>{}; // 연금 회차 → 당첨번호

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final all = await (widget.loader ?? PurchaseRecords.load)();
    final r = widget.where == null ? all : all.where(widget.where!).toList();
    for (final round in {for (final x in r) if (!x.isPension) x.round}) {
      if (_wins[round] != null) continue;
      try {
        _wins[round] = await (widget.winLoader ?? SupabaseService.getWinningNumbersForRound)(round);
      } catch (_) {}
    }
    for (final round in {for (final x in r) if (x.isPension) x.round}) {
      if (_pwins[round] != null) continue;
      try {
        _pwins[round] = await (widget.pensionWinLoader ?? SupabaseService.getPensionWinningForRound)(round);
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() => _records = r);
    // 로또 · 연금 각각 가장 최근 추첨 회차에 당첨이 있으면
    bool won(bool pension) {
      final drawn = [for (final x in r) if (x.isPension == pension && _drawn(x)) x.round];
      final last = drawn.isEmpty ? null : drawn.reduce(max);
      return r.any((x) => x.isPension == pension && x.round == last && _bestRank(x) != null);
    }
    widget.onWin?.call(won(false) || won(true));
  }

  bool _drawn(PurchaseRecord r) => r.isPension ? _pwins[r.round] != null : _wins[r.round] != null;

  int? _rank(PurchaseRecord r, List<int> g) {
    if (r.isPension) {
      final p = _pwins[r.round];
      return p == null ? null : pensionRank(g, p);
    }
    final w = _wins[r.round];
    return w == null ? null : lottoRank(g, w.numbers, w.bonusNumber);
  }

  int? _bestRank(PurchaseRecord r) => [for (final g in r.games) _rank(r, g)]
      .whereType<int>()
      .fold<int?>(null, (a, b) => a == null || pensionOrder(b) < pensionOrder(a) ? b : a);

  Future<void> _add() async {
    if (await openPurchaseRecord(context)) _load();
  }

  Future<void> _delete(PurchaseRecord r) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('구입 기록 삭제'),
        content: Text('${r.round}회${r.storeName.isEmpty ? '' : ' · ${r.storeName}'} 기록을 지울까요?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('취소')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('삭제')),
        ],
      ),
    );
    if (ok != true) return;
    await PurchaseRecords.remove(r.id);
    _load();
  }

  Widget _card(PurchaseRecord r) {
    final w = _wins[r.round];
    final p = _pwins[r.round];
    final ranks = [for (final g in r.games) _rank(r, g)];
    final best = _bestRank(r);
    final (String status, Color sc) = r.games.isEmpty
        ? ('번호 없이 판매점만 기록', Colors.blueGrey)
        : !_drawn(r)
        ? ('추첨 전 · 당첨번호 나오면 자동 확인', Colors.blueGrey)
        : best == null
        ? ('낙첨', Colors.grey.shade600)
        : ('🎉 축하합니다! ${r.isPension ? '연금 ' : ''}${pensionRankLabel(best)} 당첨!', const Color(0xFFB8860B));
    return Container(
      key: ValueKey('purchase_${r.id}'),
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        // 당첨 — 노란 축하 표시
        color: best != null ? const Color(0xFFFFF8E1) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: best != null ? const Color(0xFFFFD54F) : Colors.grey.shade200, width: best != null ? 2 : 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '${r.isPension ? '연금 ' : ''}${r.round}회',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: r.isPension ? _pc : _c),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  widget.listOnly ? '' : r.storeName.isEmpty ? '구입 번호' : r.storeName, // 판매점 카드 안에서는 이름 생략
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontWeight: FontWeight.w800, color: r.storeName.isEmpty ? Colors.grey.shade600 : null),
                ),
              ),
              if (!r.isPension && r.storeCode.isNotEmpty && r.games.length < 5)
                IconButton(
                  key: ValueKey('purchase_add_qr_${r.id}'),
                  tooltip: 'QR로 번호 넣기',
                  visualDensity: VisualDensity.compact,
                  onPressed: () async {
                    if (await openPurchaseRecord(context, existing: r, startQr: true)) _load();
                  },
                  icon: const Icon(Icons.qr_code_scanner_rounded, size: 20, color: _c),
                ),
              if (!r.isPension && r.storeCode.isNotEmpty && r.games.length < 5)
                TextButton(
                  key: ValueKey('purchase_add_numbers_${r.id}'),
                  style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                  onPressed: () async {
                    if (await openPurchaseRecord(context, existing: r)) _load();
                  },
                  child: Text(r.games.isEmpty ? '번호 추가' : '번호 더 넣기', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                ),
              GestureDetector(
                onTap: () => _delete(r),
                child: Icon(Icons.delete_outline, size: 20, color: Colors.grey.shade400),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            status,
            key: ValueKey('purchase_status_${r.id}'),
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w900, color: sc),
          ),
          const SizedBox(height: 6),
          if (r.isPension)
            for (final (i, g) in r.games.indexed) _pensionRow(g, p, ranks[i])
          else
          for (final (i, g) in r.games.indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                children: [
                  SizedBox(
                    width: 18,
                    child: Text(
                      rowLabel(i),
                      style: TextStyle(fontWeight: FontWeight.w900, color: Colors.grey.shade600),
                    ),
                  ),
                  for (final n in g)
                    Padding(
                      padding: const EdgeInsets.only(right: 4),
                      // 추첨 후: 맞은 번호만 색, 나머지는 흐리게
                      child: Opacity(
                        opacity: w == null || w.numbers.contains(n) || (ranks[i] == 2 && n == w.bonusNumber) ? 1 : 0.28,
                        // 맞은 당첨번호는 진한 외곽선으로 또렷하게
                        child: numberBall('$n', lottoRangeColor(n), size: 28, fontSize: 11.5,
                            ring: w != null && (w.numbers.contains(n) || (ranks[i] == 2 && n == w.bonusNumber)) ? const Color(0xFF212121) : null),
                      ),
                    ),
                  const Spacer(),
                  if (w != null)
                    Text(
                      ranks[i] == null ? '${g.where(w.numbers.contains).length}개' : '${ranks[i]}등',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w900,
                        color: ranks[i] == null ? Colors.grey : const Color(0xFFD84315),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// 연금 한 장 — '1조 6 9 3 7 8 2', 추첨 뒤엔 맞은 끝자리만 진하게
  Widget _pensionRow(List<int> g, PensionWinningNumber? p, int? rank) {
    final d = g.sublist(1);
    var tail = 0; // 끝에서부터 맞은 자리 수
    if (p != null) {
      while (tail < 6 && '${d[5 - tail]}' == p.winningNumber[5 - tail]) {
        tail++;
      }
    }
    final all = rank == 1 || rank == 2 || rank == 8;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(children: [
        Opacity(
          opacity: p == null || rank == 1 || rank == 8 ? 1 : 0.28,
          child: numberBall('${g[0]}조', _pc, size: 34, fontSize: 11),
        ),
        const SizedBox(width: 6),
        for (final (i, n) in d.indexed)
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: Opacity(
              opacity: p == null || all || i >= 6 - tail ? 1 : 0.28,
              child: numberBall('$n', Colors.blueGrey.shade600, size: 28, fontSize: 12,
                  ring: p != null && rank != null && (all || i >= 6 - tail) ? const Color(0xFF212121) : null),
            ),
          ),
        const Spacer(),
        if (p != null)
          Text(rank == null ? '낙첨' : pensionRankLabel(rank),
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: rank == null ? Colors.grey : const Color(0xFFD84315))),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final r = _records;
    if (widget.listOnly) {
      if (r == null || r.isEmpty) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('이 판매점에서 산 번호 (${r.length})', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: _c)),
          const SizedBox(height: 6),
          ...r.map(_card),
        ]),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Icon(Icons.receipt_long_rounded, color: _c, size: 22),
            const SizedBox(width: 8),
            Expanded(
              child: const Text('구매번호 입력', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            ),
            FilledButton.icon(
              key: const ValueKey('purchase_add'),
              style: FilledButton.styleFrom(backgroundColor: _c, visualDensity: VisualDensity.compact),
              onPressed: _add,
              icon: const Icon(Icons.add, size: 18),
              label: const Text('구입 기록', style: TextStyle(fontWeight: FontWeight.w800)),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(top: 14, bottom: 8),
          child: Text('구매한 번호${r == null ? '' : ' (${r.length})'}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        ),
        if (r == null)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (r.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              '산 번호를 기록해 두면 추첨 뒤 당첨 여부를 자동으로 알려 드립니다.\n판매점 상세 화면의 [여기서 산 번호 기록]이나 위 버튼으로 QR을 찍어 보세요.',
              style: TextStyle(fontSize: 12.5, color: Colors.grey.shade600, height: 1.5),
            ),
          )
        else
          ...r.map(_card),
      ],
    );
  }
}
