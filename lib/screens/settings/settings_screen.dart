import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../services/app_settings_service.dart';
import '../../services/gemma_download_manager.dart';
import '../../services/gemma_ondevice_service.dart';
import '../../services/storage_stats.dart';
import '../../theme/app_theme.dart';
import 'ai_tile.dart';
import 'advanced_settings_screen.dart';
import 'jubako.dart';
import 'saved_places_tile.dart';
import 'settings_footer.dart';
import 'settings_widgets.dart';

/// 設定。弁当箱のように升を詰めた1画面で、縦でも横でも送らずに全部が見える。
/// 箱は漆塗りの重箱にして、仕切りのバランと箸を添える([Jubako])。
///
/// 升の大きさが大事さを表す(いちばん大きい升がAI)。見出しや説明は置かず、
/// 項目の名前で分かることは書かない。説明が要るのは実行する直前
/// (ダウンロードの大きさなど)なので、そこで伝える。
/// めったに触らないもの(バックアップ・フォント・このアプリについて)は
/// 詳細設定の中にしまう。
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  /// 広い画面でも升が間延びしない幅(縦向き / 横向き)
  static const double _maxPortraitWidth = 560;
  static const double _maxLandscapeWidth = 960;

  /// 溜まっている記録の量。記録の量の升に出す
  StorageStats? _stats;

  /// カメラロールに保存する写真へ位置情報を埋め込むか
  bool _exportExifGps = true;

  @override
  void initState() {
    super.initState();
    _exportExifGps = AppSettings.exportExifGps;
    _loadStats();
    // AIの升に出すモデルの状態を、実際の状態に合わせ直す
    GemmaDownloadManager.instance.refreshInstalled(GemmaModelKind.e2b);
  }

  Future<void> _loadStats() async {
    try {
      final stats = await StorageStats.load();
      if (mounted) setState(() => _stats = stats);
    } catch (e) {
      // 数えられなくても設定は使える。欄を「—」のままにしておく
      debugPrint('[Settings] storage stats failed: $e');
    }
  }

  Future<void> _setExportExifGps(bool enabled) async {
    await AppSettings.setExportExifGps(enabled);
    if (mounted) setState(() => _exportExifGps = enabled);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('設定')),
      body: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            // 画面の高さにぴったり詰める。送らせない(升が小さくなったら
            // 升の側で中身を縮める)
            final landscape = constraints.maxWidth > constraints.maxHeight;
            return Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: landscape ? _maxLandscapeWidth : _maxPortraitWidth,
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  child: Column(
                    children: [
                      Expanded(child: _buildBento(landscape: landscape)),
                      // 箸と版の行は詰めずに、箱からも互いからも離す
                      const SizedBox(height: 20),
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 24),
                        child: Chopsticks(),
                      ),
                      const SizedBox(height: 16),
                      const SettingsFooter(),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  /// 弁当箱。縦向きは上にAIと記録・場所、下に小さい升。
  /// 横向きは同じ升を左から右へ並べ直す。
  Widget _buildBento({required bool landscape}) {
    const gapW = SizedBox(width: BentoTile.gap);
    const gapH = SizedBox(height: BentoTile.gap);

    final side = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: _StatsTile(stats: _stats)),
        gapH,
        const Expanded(child: SavedPlacesTile()),
      ],
    );

    final smallTiles = _buildSmallTiles();
    final small = Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < smallTiles.length; i++) ...[
          if (i > 0) gapW,
          Expanded(child: smallTiles[i]),
        ],
      ],
    );

    final Widget box;
    if (landscape) {
      box = Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Expanded(flex: 3, child: AiTile()),
          _baran,
          Expanded(flex: 2, child: side),
          gapW,
          Expanded(flex: 3, child: small),
        ],
      );
    } else {
      box = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            flex: 5,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Expanded(flex: 3, child: AiTile()),
                _baran,
                Expanded(flex: 2, child: side),
              ],
            ),
          ),
          gapH,
          Expanded(flex: 2, child: small),
        ],
      );
    }

    return Jubako(padding: BentoTile.gap, child: box);
  }

  /// AIの升と右の列の間の仕切り。ここだけをバランにする
  static const _baran = Padding(
    padding: EdgeInsets.symmetric(horizontal: 2),
    child: Baran(),
  );

  /// 詳細設定を開く。中で復元したかもしれないので、戻ったら記録の量を
  /// 数え直す(場所の升は書き込みの知らせで読み直される)
  Future<void> _openAdvanced() async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const AdvancedSettingsScreen()));
    if (mounted) _loadStats();
  }

  /// 小さい升(詳細設定・位置情報)
  List<Widget> _buildSmallTiles() {
    final karaage = JubakoColors.of(context).karaage;

    return [
      // めったに変えないもの(フォントなど)は、升を分けずにここへまとめる。
      // 唐揚げの升
      BentoTile(
        minContentSize: BentoTile.smallMinSize,
        color: karaage.color,
        onTap: _openAdvanced,
        child: OnFood(
          food: karaage,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const BentoTileIcon(Icons.tune),
              const Spacer(),
              const BentoTileLabel('詳細設定'),
              Text(
                'バックアップなど',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, color: karaage.inkMuted),
              ),
            ],
          ),
        ),
      ),
      // 付けるかどうかは保存のたびに尋ねるので、ここでは説明しない
      BentoToggleTile(
        icon: Icons.add_location_alt_outlined,
        label: '写真に位置情報',
        value: _exportExifGps,
        onChanged: _setExportExifGps,
      ),
    ];
  }
}

/// 記録の量の升(件数・枚数・写真の容量)
class _StatsTile extends StatelessWidget {
  const _StatsTile({required this.stats});

  /// まだ数えていない・数えられなかったら null(「—」を出す)
  final StorageStats? stats;

  @override
  Widget build(BuildContext context) {
    final tokens = KokoTokens.of(context);
    // 鮭の升。押しても何も起きないので、押せる升と違って押した跡を出さない
    final salmon = JubakoColors.of(context).salmon;
    final stats = this.stats;
    final fmt = NumberFormat('#,###');
    const noValue = '—';

    Widget row(String label, String value) => Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Text(label, style: TextStyle(fontSize: 11.5, color: salmon.inkMuted)),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.end,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: tokens.numeral.copyWith(fontSize: 17, color: salmon.ink),
          ),
        ),
      ],
    );

    return BentoTile(
      color: salmon.color,
      minContentSize: const Size(132, 112),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          row('記録', stats == null ? noValue : fmt.format(stats.mealCount)),
          row('写真', stats == null ? noValue : fmt.format(stats.photoCount)),
          row('容量', stats == null ? noValue : formatBytes(stats.photoBytes)),
        ],
      ),
    );
  }
}
