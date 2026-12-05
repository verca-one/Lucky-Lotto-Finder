// 사진 속 '공 모양 번호' 읽기 — 폰 안 글자 인식(ML Kit, 인터넷 없음)으로 글자 조각을 읽고, 공 줄만 골라 게임으로 만든다.
//   공 줄 = 같은 높이에 1~45 숫자 조각이 6개(앞에 줄 번호가 붙으면 7개), 오름차순 · 중복 없음.
//   '법칙 ★1 · 3 · ★4 …' 같은 설명 줄은 ★ · 점이 붙어 숫자만인 조각이 아니거나, 숫자가 7개를 넘어서 빠진다.
import 'dart:ui' show Rect;

import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

/// 글자 조각 (글자, 위치) → 공 줄 게임들 (위에서 아래 순, 순수 함수)
List<List<int>> parseBallRows(List<(String, Rect)> pieces) {
  final nums = [
    for (final (t, r) in pieces)
      if (RegExp(r'^\d{1,2}$').hasMatch(t.trim()) && int.parse(t.trim()) >= 1 && int.parse(t.trim()) <= 45) (int.parse(t.trim()), r),
  ]..sort((a, b) => a.$2.center.dy.compareTo(b.$2.center.dy));
  // 같은 줄로 묶기 — 세로 중심이 조각 높이의 절반 안이면 같은 줄
  final rows = <List<(int, Rect)>>[];
  for (final n in nums) {
    final last = rows.isEmpty ? null : rows.last;
    if (last != null && (n.$2.center.dy - last.first.$2.center.dy).abs() < last.first.$2.height * 0.6) {
      last.add(n);
    } else {
      rows.add([n]);
    }
  }
  final out = <List<int>>[];
  for (final row in rows) {
    row.sort((a, b) => a.$2.left.compareTo(b.$2.left));
    var v = [for (final x in row) x.$1];
    if (v.length == 7) v = v.sublist(1); // 맨 앞 줄 번호(1 · 2 …)
    if (v.length != 6 || v.toSet().length != 6) continue;
    if ([for (var i = 1; i < 6; i++) v[i] > v[i - 1]].contains(false)) continue; // 공은 오름차순으로 놓임
    out.add(v);
  }
  return out;
}

/// 사진 파일 → 공 줄 게임들
Future<List<List<int>>> readBallsFromImage(String path) async {
  final rec = TextRecognizer(script: TextRecognitionScript.latin);
  try {
    final t = await rec.processImage(InputImage.fromFilePath(path));
    return parseBallRows([
      for (final b in t.blocks)
        for (final l in b.lines)
          for (final e in l.elements) (e.text, e.boundingBox),
    ]);
  } finally {
    await rec.close();
  }
}
