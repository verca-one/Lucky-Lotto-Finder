// 사진 속 '공 모양 번호' 읽기 — 폰 안 글자 인식(ML Kit, 인터넷 없음)으로 글자 조각을 읽고, 공 줄만 골라 게임으로 만든다.
//   공 줄 = 같은 높이에 1~45 숫자 조각이 6개(앞에 줄 번호가 붙으면 7개), 오름차순 · 중복 없음.
//   '법칙 ★1 · 3 · ★4 …' 같은 설명 줄은 ★ · 점이 붙어 숫자만인 조각이 아니거나, 숫자가 7개를 넘어서 빠진다.
import 'dart:io';
import 'dart:isolate';
import 'dart:ui' show Rect;

import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image/image.dart' as img;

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

/// 공 색을 모두 검게 — 색이 있거나(채도) 어두운 곳은 검정, 흰색에 가까운 곳(공 안 숫자 · 바탕)은 흰색.
///   노란 공 위 흰 숫자처럼 대비가 약한 공도 '검은 공 + 흰 숫자'가 된다 (2026-12-05 — 노란 공 줄이 안 읽혀 한 줄만 들어감)
img.Image ballContrast(img.Image src) {
  final out = img.Image(width: src.width, height: src.height);
  for (final p in src) {
    final r = p.r.toInt(), g = p.g.toInt(), b = p.b.toInt();
    final mx = [r, g, b].reduce((a, c) => a > c ? a : c), mn = [r, g, b].reduce((a, c) => a < c ? a : c);
    final lum = 0.299 * r + 0.587 * g + 0.114 * b;
    final sat = mx == 0 ? 0.0 : (mx - mn) / mx;
    final v = sat > 0.25 || lum < 215 ? 0 : 255;
    out.setPixelRgb(p.x, p.y, v, v, v);
  }
  return out;
}

/// 두 번 읽은 결과 합치기 — 같은 게임은 한 번만, 먼저 읽은 쪽 순서 (순수 함수)
List<List<int>> mergeRows(List<List<int>> a, List<List<int>> b) =>
    [...a, for (final g in b) if (!a.any((x) => x.join(',') == g.join(','))) g];

/// 사진 파일 → 공 줄 게임들 (공 색을 검게 바꾼 그림 + 원본 둘 다 읽어 합침)
Future<List<List<int>>> readBallsFromImage(String path) async {
  final rec = TextRecognizer(script: TextRecognitionScript.latin);
  Future<List<List<int>>> read(InputImage i) async {
    final t = await rec.processImage(i);
    return parseBallRows([
      for (final b in t.blocks)
        for (final l in b.lines)
          for (final e in l.elements) (e.text, e.boundingBox),
    ]);
  }

  try {
    var bw = <List<int>>[];
    final bytes = await File(path).readAsBytes();
    // 그림 바꾸기는 화면이 멈추지 않게 따로 (큰 캡처는 수백만 점)
    final png = await Isolate.run(() {
      final src = img.decodeImage(bytes);
      return src == null ? null : img.encodePng(ballContrast(img.bakeOrientation(src)));
    });
    if (png != null) {
      final f = File('${Directory.systemTemp.path}/ball_bw_${DateTime.now().microsecondsSinceEpoch}.png');
      await f.writeAsBytes(png);
      try {
        bw = await read(InputImage.fromFilePath(f.path));
      } finally {
        f.delete().ignore();
      }
    }
    return mergeRows(bw, await read(InputImage.fromFilePath(path)));
  } finally {
    await rec.close();
  }
}
