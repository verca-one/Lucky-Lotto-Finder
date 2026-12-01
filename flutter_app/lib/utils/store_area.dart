/// 판매점 주소 → '도 시 구 동' 까지 (2026-12-02 사용자 지시: 판매점에 도 · 시 · 동까지 표기)
/// 도로명 주소라 동이 없으면 괄호 안 동(예: '(매산동)')을 쓰고, 그것도 없으면 도로명까지.
/// shortcut: 괄호 동이 없는 도로명 주소는 동을 알 수 없음, 판매점 표에 법정동이 생기면 그걸 쓸 것
String storeArea(String address, {String region = ''}) {
  final a = address.trim();
  if (a.isEmpty) return region;
  final words = a.split(RegExp(r'\s+'));
  final out = <String>[];
  for (final w in words) {
    if (out.isEmpty || RegExp(r'(시|도|군|구)$').hasMatch(w)) {
      out.add(w);
      continue;
    }
    if (RegExp(r'(동|읍|면|가)$').hasMatch(w) && !RegExp(r'\d').hasMatch(w.substring(w.length - 1))) {
      out.add(w);
      return out.join(' ');
    }
    break;
  }
  final dong = RegExp(r'\(([^)]*?)\)').firstMatch(a)?.group(1)?.split(',').map((x) => x.trim()).firstWhere(
      (x) => RegExp(r'(동|읍|면|리|\d가)$').hasMatch(x), orElse: () => '');
  if (dong != null && dong.isNotEmpty) return '${out.join(' ')} $dong';
  final road = words.length > out.length ? words[out.length] : '';
  return road.isEmpty ? out.join(' ') : '${out.join(' ')} $road';
}
