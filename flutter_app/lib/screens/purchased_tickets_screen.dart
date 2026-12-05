// 즐겨찾기 › 구입복권 탭 (2026-12-05 사용자 지시) — 산 복권만 모아 봄: 구입 기록(로또 · 연금, 판매점 · 번호 · 당첨 확인) + 추천에서 저장한 번호
//   예전에는 '즐겨찾기' 탭 안에 판매점 카드와 섞여 있었다. 즐겨찾기 탭은 이제 판매점 즐겨찾기만.
import 'package:flutter/material.dart';

import 'my_numbers_screen.dart';
import 'purchase_record_screen.dart' show PurchaseRecordsSection;

class PurchasedTicketsScreen extends StatefulWidget {
  const PurchasedTicketsScreen({super.key});
  @override
  State<PurchasedTicketsScreen> createState() => _PurchasedTicketsScreenState();
}

class _PurchasedTicketsScreenState extends State<PurchasedTicketsScreen> with AutomaticKeepAliveClientMixin {
  bool _won = false; // 최근 추첨 회차에 당첨된 기록이 있으면 당첨 그림
  int _rev = 0;

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return RefreshIndicator(
      onRefresh: () async => setState(() => _rev++),
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          if (_won) Image.asset('assets/vito.png', key: const ValueKey('tickets_win_image'), width: double.infinity, height: 300, fit: BoxFit.cover),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: PurchaseRecordsSection(
              key: ValueKey('tickets_$_rev'),
              onWin: (v) {
                if (mounted && v != _won) setState(() => _won = v);
              },
            ),
          ),
          const Divider(height: 24, indent: 16, endIndent: 16),
          MyNumbersScreen(key: ValueKey('tickets_my_numbers_$_rev')),
        ],
      ),
    );
  }
}
