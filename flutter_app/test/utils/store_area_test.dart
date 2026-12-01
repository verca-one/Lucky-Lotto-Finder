import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_app/utils/store_area.dart';

void main() {
  test('판매점 주소 → 도 시 구 동', () {
    expect(storeArea('경기 수원시 팔달구 매산로 2'), '경기 수원시 팔달구 매산로');
    expect(storeArea('서울 종로구 종로 2 1층(종로3가동)'), '서울 종로구 종로3가동');
    expect(storeArea('전북 전주시 완산구 효자동1가 123'), '전북 전주시 완산구 효자동1가');
    expect(storeArea('경남 창원시 마산합포구 산호동 12-3'), '경남 창원시 마산합포구 산호동');
    expect(storeArea('', region: '울산'), '울산');
  });
}
