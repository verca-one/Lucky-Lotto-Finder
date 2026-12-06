import 'package:flutter_app/services/store_photos.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('사진 id — uuid v4 모양 · 매번 다름', () {
    final a = StorePhotos.newUuid(), b = StorePhotos.newUuid();
    expect(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$').hasMatch(a), isTrue, reason: a);
    expect(a, isNot(b));
  });
}
