import 'dart:io';
import 'dart:ui';

import 'package:flutter_app/services/ball_ocr.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  test('공 색 · 흰 숫자 구분 — 노랑 · 파랑 · 빨강 · 회색 · 초록은 공, 흰색 · 남색 글씨는 아님', () {
    for (final c in [(251, 196, 0), (105, 200, 242), (255, 114, 114), (170, 170, 170), (176, 216, 64)]) {
      expect(isBallColor(c.$1, c.$2, c.$3), isTrue, reason: '$c');
    }
    expect(isBallColor(255, 255, 255), isFalse);
    expect(isBallColor(30, 40, 110), isFalse); // 남색 줄 번호 · 법칙 글씨
    expect(isDigitWhite(250, 250, 250), isTrue);
    expect(isDigitWhite(251, 196, 0), isFalse);
  });

  test('그림에서 공 찾기 → 6개 줄만 · 왼쪽부터', () {
    final im = img.Image(width: 600, height: 300);
    img.fill(im, color: img.ColorRgb8(255, 255, 255));
    final colors = [img.ColorRgb8(251, 196, 0), img.ColorRgb8(105, 200, 242), img.ColorRgb8(170, 170, 170)];
    for (var i = 0; i < 6; i++) {
      img.fillCircle(im, x: 50 + i * 90, y: 60, radius: 30, color: colors[i % 3]);
      img.fillRect(im, x1: 45 + i * 90, y1: 50, x2: 55 + i * 90, y2: 70, color: img.ColorRgb8(255, 255, 255)); // 흰 숫자 자리
    }
    for (var i = 0; i < 4; i++) {
      img.fillCircle(im, x: 50 + i * 90, y: 200, radius: 30, color: colors[0]); // 4개뿐인 줄
    }
    img.drawString(im, '1', font: img.arial24, x: 5, y: 50, color: img.ColorRgb8(30, 40, 110));
    final rows = ballRows(findBalls(im));
    expect(rows.length, 1);
    expect(rows.single.map((b) => b.x).toList(), [for (var i = 0; i < 6; i++) 21 + i * 90]);
  });

  test('번호판 글자 → 줄마다 6개 · 칸 밖 · 46 이상 · 순서 틀린 줄은 버림', () {
    (String, Rect) at(String t, int row, int col) => (t, Rect.fromLTWH(120.0 + col * 260 + 40, 120.0 + row * 260 + 40, 50, 60));
    final pieces = [
      for (final (c, n) in [1, 24, 25, 31, 34, 40].indexed) at('$n', 0, c),
      for (final (c, n) in [11, 18, 32, 33, 34, 40].indexed) at(c == 0 ? '1l' : '$n', 1, c), // '1l' → 숫자만 '1' (줄 버려짐: 1 < 18 이지만 다음 줄 확인용)
      for (final (c, n) in [9, 11, 12, 22, 32, 38].indexed) at('$n', 2, c),
      for (final (c, n) in [9, 3, 12, 22, 32, 38].indexed) at('$n', 3, c),
    ];
    expect(sheetGames(pieces, 4), [
      [1, 24, 25, 31, 34, 40],
      [1, 18, 32, 33, 34, 40],
      [9, 11, 12, 22, 32, 38],
    ]);
  });

  test('보내 주신 캡처 — 공 30개 · 다섯 줄을 찾음', () {
    final f = File(r'C:\Users\rhwm\AppData\Local\Temp\claude\14d739be1f6db065\37e08497-eafa-42b0-a73d-3360f0518984\images\178.png');
    if (!f.existsSync()) return; // 이 PC 에만 있는 파일
    var im = img.decodeImage(f.readAsBytesSync())!;
    im = img.copyResize(im, width: im.width * 4, interpolation: img.Interpolation.cubic);
    final rows = ballRows(findBalls(im));
    expect(rows.length, 5);
    File(r'C:\Users\rhwm\AppData\Local\Temp\claude\14d739be1f6db065\37e08497-eafa-42b0-a73d-3360f0518984\scratchpad\sheet.png')
        .writeAsBytesSync(img.encodePng(ballSheet(im, rows)));
  });
}
