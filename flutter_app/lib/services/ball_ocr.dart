// 사진 속 '공 모양 번호' 읽기 — 폰 안에서만 (ML Kit 글자 인식, 인터넷 없음)
//   1) 공을 색으로 찾는다 (노랑 · 파랑 · 빨강 · 회색 · 초록 동그라미, 가운데 흰 숫자는 구멍)
//   2) 같은 높이의 공 6개를 한 줄로 묶는다 (줄 번호 · '법칙' 글씨는 남색이라 공이 아님)
//   3) 공마다 흰 숫자만 검은 글씨로 바꿔 크게 키운 '번호판' 그림을 만들어 읽는다
//      (2026-12-05 — 공 위 흰 숫자를 그대로 읽으면 다섯 줄 중 공 몇 개만 읽혀 한 줄도 못 찾았음)
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image/image.dart' as img;

/// 공 위치 (작업 그림 기준 픽셀)
typedef BallBox = ({int x, int y, int w, int h});

/// 공 색인가 — 색이 있고 어둡지 않거나(노랑 · 파랑 · 빨강 · 초록), 중간 회색 (흰 숫자 · 흰 바탕 · 남색 글씨는 아님)
bool isBallColor(int r, int g, int b) {
  final mx = r > g ? (r > b ? r : b) : (g > b ? g : b), mn = r < g ? (r < b ? r : b) : (g < b ? g : b);
  final lum = 0.299 * r + 0.587 * g + 0.114 * b;
  final sat = mx == 0 ? 0.0 : (mx - mn) / mx;
  return sat > 0.25 ? lum > 90 : lum >= 120 && lum <= 205;
}

/// 흰 숫자 픽셀인가
bool isDigitWhite(int r, int g, int b) {
  final mx = r > g ? (r > b ? r : b) : (g > b ? g : b), mn = r < g ? (r < b ? r : b) : (g < b ? g : b);
  return 0.299 * r + 0.587 * g + 0.114 * b > 200 && (mx == 0 ? 0.0 : (mx - mn) / mx) < 0.3;
}

/// 공 찾기 — 공 색 덩어리 중 정사각형에 가깝고(가로/세로 0.8~1.25) 속이 적당히 찬(45~90%, 숫자 구멍) 것
List<BallBox> findBalls(img.Image im) {
  final w = im.width, h = im.height;
  final px = im.getBytes(order: img.ChannelOrder.rgb);
  final mask = Uint8List(w * h);
  for (var i = 0; i < w * h; i++) {
    if (isBallColor(px[i * 3], px[i * 3 + 1], px[i * 3 + 2])) mask[i] = 1;
  }
  final seen = Uint8List(w * h), stack = <int>[], out = <BallBox>[];
  final minSide = (w * 0.03).round();
  for (var s = 0; s < w * h; s++) {
    if (mask[s] == 0 || seen[s] == 1) continue;
    var x0 = w, y0 = h, x1 = 0, y1 = 0, area = 0;
    seen[s] = 1;
    stack.add(s);
    while (stack.isNotEmpty) {
      final p = stack.removeLast(), x = p % w, y = p ~/ w;
      area++;
      if (x < x0) x0 = x;
      if (x > x1) x1 = x;
      if (y < y0) y0 = y;
      if (y > y1) y1 = y;
      for (final q in [p - 1, p + 1, p - w, p + w]) {
        if (q < 0 || q >= w * h || seen[q] == 1 || mask[q] == 0) continue;
        if ((q == p - 1 && x == 0) || (q == p + 1 && x == w - 1)) continue;
        seen[q] = 1;
        stack.add(q);
      }
    }
    final bw = x1 - x0 + 1, bh = y1 - y0 + 1, fill = area / (bw * bh);
    if (bw < minSide || bw / bh < 0.8 || bw / bh > 1.25 || fill < 0.45 || fill > 0.9) continue;
    out.add((x: x0, y: y0, w: bw, h: bh));
  }
  return out;
}

/// 공을 줄로 묶기 — 세로 중심이 공 높이의 절반 안이면 같은 줄, 왼쪽부터. 공이 정확히 6개인 줄만 (순수 함수)
List<List<BallBox>> ballRows(List<BallBox> balls) {
  final s = [...balls]..sort((a, b) => (a.y + a.h / 2).compareTo(b.y + b.h / 2));
  final rows = <List<BallBox>>[];
  for (final b in s) {
    final last = rows.isEmpty ? null : rows.last;
    if (last != null && ((b.y + b.h / 2) - (last.first.y + last.first.h / 2)).abs() < last.first.h / 2) {
      last.add(b);
    } else {
      rows.add([b]);
    }
  }
  return [
    for (final r in rows)
      if (r.length == 6) r..sort((a, b) => a.x.compareTo(b.x)),
  ];
}

const _cell = 140, _gap = 120; // 번호판 칸 크기 · 칸 사이 (글자가 한 조각으로 붙지 않게 넓게)

/// 번호판 그림 — 공마다 흰 숫자만 검은 글씨로, 흰 바탕 칸에 크게. 칸 위치는 (줄, 자리)로 계산
img.Image ballSheet(img.Image im, List<List<BallBox>> rows) {
  final sheet = img.Image(width: _gap + 6 * (_cell + _gap), height: _gap + rows.length * (_cell + _gap));
  img.fill(sheet, color: img.ColorRgb8(255, 255, 255));
  for (final (ri, row) in rows.indexed) {
    for (final (ci, b) in row.indexed) {
      // 공 원 안쪽의 흰 숫자 → 검정 (공 테두리 밖 흰 바탕은 뺌), 숫자 부분만 잘라 칸 높이에 맞춰 크게
      final crop = img.Image(width: b.w, height: b.h);
      var x0 = b.w, y0 = b.h, x1 = -1, y1 = -1;
      for (var y = 0; y < b.h; y++) {
        for (var x = 0; x < b.w; x++) {
          final p = im.getPixel(b.x + x, b.y + y);
          final dx = x - b.w / 2, dy = y - b.h / 2, inCircle = dx * dx + dy * dy < (b.w * b.w) / 4 * 0.8;
          final on = inCircle && isDigitWhite(p.r.toInt(), p.g.toInt(), p.b.toInt());
          final v = on ? 0 : 255;
          crop.setPixelRgb(x, y, v, v, v);
          if (on) {
            if (x < x0) x0 = x;
            if (x > x1) x1 = x;
            if (y < y0) y0 = y;
            if (y > y1) y1 = y;
          }
        }
      }
      if (x1 < 0) continue; // 숫자가 안 보이는 공
      final digit = img.copyCrop(crop, x: x0, y: y0, width: x1 - x0 + 1, height: y1 - y0 + 1);
      final hh = (_cell * 0.7).round(), ww = (digit.width * hh / digit.height).round().clamp(1, _cell);
      img.compositeImage(sheet, img.copyResize(digit, width: ww, height: hh, interpolation: img.Interpolation.average),
          dstX: _gap + ci * (_cell + _gap) + (_cell - ww) ~/ 2, dstY: _gap + ri * (_cell + _gap) + (_cell - hh) ~/ 2);
    }
  }
  return sheet;
}

/// 번호판에서 읽은 글자 조각 → 줄마다 6개 번호 (칸 안에 1~45 숫자 하나씩, 오름차순 · 중복 없음인 줄만, 순수 함수)
List<List<int>> sheetGames(List<(String, Rect)> pieces, int rows) {
  final cells = List.generate(rows, (_) => List<int?>.filled(6, null));
  for (final (t, r) in pieces) {
    final ci = ((r.center.dx - _gap / 2) / (_cell + _gap)).floor(), ri = ((r.center.dy - _gap / 2) / (_cell + _gap)).floor();
    final d = t.replaceAll(RegExp(r'[^0-9]'), '');
    if (ri < 0 || ri >= rows || ci < 0 || ci > 5 || d.isEmpty || d.length > 2) continue;
    final n = int.parse(d);
    if (n >= 1 && n <= 45) cells[ri][ci] = n;
  }
  return [
    for (final c in cells)
      if (c.every((n) => n != null) && c.toSet().length == 6 && [for (var i = 1; i < 6; i++) c[i]! > c[i - 1]!].every((ok) => ok))
        [for (final n in c) n!],
  ];
}

/// 사진 파일 → 공 줄 게임들
Future<List<List<int>>> readBallsFromImage(String path) async {
  final bytes = await File(path).readAsBytes();
  // 그림 처리는 화면이 멈추지 않게 따로
  final made = await Isolate.run(() {
    var src = img.decodeImage(bytes);
    if (src == null) return null;
    src = img.bakeOrientation(src);
    if (src.width > 1200) src = img.copyResize(src, width: 1200);
    final rows = ballRows(findBalls(src));
    return rows.isEmpty ? null : (img.encodePng(ballSheet(src, rows)), rows.length);
  });
  if (made == null) return const [];
  final f = File('${Directory.systemTemp.path}/ball_sheet_${DateTime.now().microsecondsSinceEpoch}.png');
  await f.writeAsBytes(made.$1);
  final rec = TextRecognizer(script: TextRecognitionScript.latin);
  try {
    final t = await rec.processImage(InputImage.fromFilePath(f.path));
    return sheetGames([
      for (final b in t.blocks)
        for (final l in b.lines)
          for (final e in l.elements) (e.text, e.boundingBox),
    ], made.$2);
  } finally {
    await rec.close();
    f.delete().ignore();
  }
}
