import 'package:flutter_app/screens/favorites_screen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('즐겨찾기 당첨 배너 — 그 회차 추첨(토 20시) 뒤 ~ 월요일까지만', () {
    // 1252회 = 2026-11-28(토) 추첨
    expect(winnerBannerOpen(1252, DateTime.utc(2026, 11, 28, 12)), isTrue);   // 토 21시 KST
    expect(winnerBannerOpen(1252, DateTime.utc(2026, 11, 30, 14, 59)), isTrue); // 월 23:59 KST
    expect(winnerBannerOpen(1252, DateTime.utc(2026, 11, 30, 15)), isFalse);  // 화 0시 KST
    expect(winnerBannerOpen(1252, DateTime.utc(2026, 12, 5, 3)), isFalse);    // 다음 토요일 낮 (1253회 추첨 전)
  });
}
