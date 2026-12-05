import 'dart:ui';

import 'package:flutter_app/services/ball_ocr.dart';
import 'package:flutter_test/flutter_test.dart';

(String, Rect) p(String t, double x, double y, {double h = 30}) => (t, Rect.fromLTWH(x, y, 24, h));

void main() {
  test('공 줄만 읽기 — 줄 번호 빼고 · 법칙 줄 · 겹치거나 순서가 틀린 줄은 버림', () {
    final pieces = [
      // 1번 줄: 줄 번호 1 + 공 6개
      p('1', 10, 100), for (final (i, n) in [1, 24, 25, 31, 34, 40].indexed) p('$n', 60.0 + i * 50, 102),
      // 그 아래 법칙 줄 (작은 글씨, ★ · 점이 붙음)
      p('법칙', 60, 140, h: 14), p('★1·3·★4·★5·6·7·9·10·11·12', 110, 140, h: 14),
      // 2번 줄: 공 6개만
      for (final (i, n) in [11, 18, 32, 33, 34, 40].indexed) p('$n', 60.0 + i * 50, 200),
      // 법칙 줄이 점마다 쪼개져 읽힌 경우 — 숫자가 6개를 넘어 버림
      for (final (i, n) in [1, 2, 3, 4, 5, 6, 7, 9, 10].indexed) p('$n', 60.0 + i * 30, 240, h: 14),
      // 순서가 틀린 줄 · 46 이상
      for (final (i, n) in [5, 3, 8, 9, 10, 11].indexed) p('$n', 60.0 + i * 50, 300),
      for (final (i, n) in [5, 6, 7, 8, 9, 46].indexed) p('$n', 60.0 + i * 50, 360),
    ];
    expect(parseBallRows(pieces), [
      [1, 24, 25, 31, 34, 40],
      [11, 18, 32, 33, 34, 40],
    ]);
  });
}
