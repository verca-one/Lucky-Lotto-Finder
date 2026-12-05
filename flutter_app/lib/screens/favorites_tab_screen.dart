import 'package:flutter/material.dart';
import '../widgets/home_round_header.dart' show DragonBlueLayer;
import 'favorites_screen.dart';
import 'my_numbers_screen.dart';
import 'purchase_record_screen.dart' show openPurchaseRecord;
import 'purchased_tickets_screen.dart';
import 'tax_calculator_screen.dart';
import 'win_records_screen.dart';

class FavoritesTabScreen extends StatefulWidget {
  const FavoritesTabScreen({super.key});

  @override
  State<FavoritesTabScreen> createState() => _FavoritesTabScreenState();
}

class _FavoritesTabScreenState extends State<FavoritesTabScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  int _rev = 0; // QR 로 기록하면 즐겨찾기 목록을 다시 읽게

  /// 용지 QR 바로 찍기 — 판매점 없이도 기록 (2026-12-05 사용자 지시)
  Future<void> _scanQr() async {
    if (await openPurchaseRecord(context, startQr: true) && mounted) {
      setState(() => _rev++);
      _tabController.animateTo(1); // 구입복권 탭
    }
  }

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) => Container(
      color: Colors.transparent, // 홈 배경(용 그림)이 보이게
      child: Column(
        children: [
          // 헤더 — 홈과 같은 파란 상자 · 배경 용 그림이 이어지게
          ClipRRect(
            borderRadius: const BorderRadius.only(bottomLeft: Radius.circular(28), bottomRight: Radius.circular(28)),
            child: Stack(children: [
              Positioned.fill(child: DragonBlueLayer(height: box.maxHeight)),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('나의', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: Colors.white60, letterSpacing: 1.0)),
                          SizedBox(height: 4),
                          // '즐겨찾기' 붓글씨 (사용자 제공 그림 · 바탕 투명, 파란 바탕 위라 흰색으로 칠함)
                          Image(
                            image: AssetImage('assets/favorites_title_brush.png'),
                            height: 46,
                            alignment: Alignment.centerLeft,
                            color: Colors.white,
                            colorBlendMode: BlendMode.srcIn,
                            semanticLabel: '즐겨찾기',
                          ),
                        ],
                      ),
                    ),
                    // 용지 QR 찍기 — 크게
                    Material(
                      color: Colors.white.withValues(alpha: 0.18),
                      shape: const CircleBorder(),
                      child: InkWell(
                        key: const ValueKey('favorites_qr'),
                        customBorder: const CircleBorder(),
                        onTap: _scanQr,
                        child: const SizedBox(
                          width: 64, height: 64,
                          child: Icon(Icons.qr_code_scanner_rounded, color: Colors.white, size: 38, semanticLabel: '용지 QR 찍기'),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TabBar(
                  controller: _tabController,
                  labelColor: Colors.white,
                  unselectedLabelColor: Colors.white54,
                  indicatorColor: Colors.white,
                  indicatorWeight: 3,
                  indicatorSize: TabBarIndicatorSize.label,
                  labelStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                  unselectedLabelStyle: const TextStyle(fontSize: 13),
                  tabs: const [
                    Tab(icon: Icon(Icons.star_rounded, size: 18), text: '즐겨찾기'),
                    Tab(key: ValueKey('tab_tickets'), icon: Icon(Icons.confirmation_number_rounded, size: 18), text: '구입복권'),
                    Tab(icon: Icon(Icons.calculate_rounded, size: 18), text: '세금계산기'),
                    Tab(icon: Icon(Icons.emoji_events_rounded, size: 18), text: '당첨기록'),
                  ],
                ),
              ],
            ),
          ),
            ]),
          ),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                // 즐겨찾기 = 판매점 즐겨찾기만 · 구입복권 = 산 번호(로또 · 연금) · 저장한 번호 (2026-12-05 사용자 지시로 나눔)
                _FavoritesSplit(rev: _rev),
                PurchasedTicketsScreen(key: ValueKey('tickets_$_rev')),
                const TaxCalculatorContent(),
                WinRecordsScreen(key: ValueKey('win_$_rev')), // 내 구매번호 중 당첨된 것 (날짜 · 등수 · 그 판매점 구매 횟수)
              ],
            ),
          ),
        ],
      ),
    ));
  }
}

/// 즐겨찾기 탭 안 — [즐겨찾기한 판매점 | 즐겨찾기한 번호] (2026-12-05 사용자 지시)
class _FavoritesSplit extends StatelessWidget {
  final int rev;
  const _FavoritesSplit({required this.rev});

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 2,
        child: Column(children: [
          const TabBar(
            key: ValueKey('fav_split_tabs'),
            labelColor: Color(0xFF1565C0),
            unselectedLabelColor: Colors.black45,
            indicatorColor: Color(0xFF1565C0),
            labelStyle: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
            tabs: [Tab(text: '즐겨찾기한 판매점'), Tab(key: ValueKey('fav_tab_numbers'), text: '즐겨찾기한 번호')],
          ),
          Expanded(
            child: TabBarView(children: [
              FavoritesScreen(key: ValueKey('fav_$rev')),
              ListView(children: [
                MyNumbersScreen(key: ValueKey('fav_numbers_$rev'), emptyText: '즐겨찾기한 번호가 없습니다.\n추천번호 옆 ☆를 누르면 여기에 모입니다.'),
              ]),
            ]),
          ),
        ]),
      );
}
