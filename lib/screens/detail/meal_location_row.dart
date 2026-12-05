import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../models/meal_log.dart';
import '../../providers/map_focus_providers.dart';
import '../../providers/meal_providers.dart';
import '../../services/location_service.dart';
import '../../theme/app_theme.dart';

/// 場所の行。マイプレイス名(自宅・職場)や店名と、座標から引いた住所を出す。
///
/// タップでマップのその場所へ寄る。記録から地図へ辿れないと、せっかく
/// 位置を持っているのに見に行けない。長押しで文字列をコピーできる
/// (店名や住所を検索したり人に送ったりするため。編集はここでは持たない)。
///
/// 住所はOS内蔵のジオコーダで引くので課金されない。座標が無い記録では
/// この行自体を出さない。
class MealLocationRow extends ConsumerWidget {
  const MealLocationRow({super.key, required this.mealLog});

  final MealLog mealLog;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = KokoTokens.of(context);
    final lat = mealLog.latitude;
    final lng = mealLog.longitude;
    final placeName = _placeLabel(ref);

    // 場所を示すものが何も無ければ行を出さない
    if (lat == null && lng == null && placeName == null) {
      return const SizedBox.shrink();
    }

    return FutureBuilder<String?>(
      // 座標があるときだけ住所を引く
      future: (lat != null && lng != null)
          ? LocationService.getAddress(lat, lng)
          : Future.value(null),
      builder: (_, snapshot) {
        final address = snapshot.data;
        final canOpenMap = lat != null && lng != null;
        final parts = [?placeName, ?address];
        if (parts.isEmpty) {
          // 座標はあるのに住所が引けなかった(通信できない・海の上など)。
          // 行ごと消すと地図へ飛べなくなるので、住所の代わりにそう書く
          if (!canOpenMap ||
              snapshot.connectionState != ConnectionState.done) {
            return const SizedBox.shrink();
          }
          parts.add('住所は分かりません（地図で見る）');
        }
        final text = parts.join('　');

        return Padding(
          padding: const EdgeInsets.only(top: 10),
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: canOpenMap
                ? () => _openInMap(context, ref, lat, lng, placeName ?? address)
                : null,
            onLongPress: () => _copyText(context, text),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
              child: Row(
                children: [
                  Icon(_placeIcon(), size: 16, color: tokens.textMuted),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      text,
                      style: TextStyle(fontSize: 13, color: tokens.textMuted),
                      maxLines: 2,
                    ),
                  ),
                  if (canOpenMap) ...[
                    const SizedBox(width: 4),
                    Icon(Icons.map_outlined, size: 16, color: tokens.textFaint),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  /// マイプレイス名か店名。どちらも無ければ null
  String? _placeLabel(WidgetRef ref) {
    if (mealLog.locationTag == 'home') return '自宅';

    final tag = mealLog.locationTag;
    if (tag != null) {
      final places = ref.watch(savedPlacesProvider).valueOrNull;
      final place = places?.where((p) => p.id == tag).firstOrNull;
      if (place != null) return place.name;
    }

    final restaurantId = mealLog.restaurantId;
    if (restaurantId != null) {
      return ref.watch(restaurantProvider(restaurantId)).valueOrNull?.name;
    }
    return null;
  }

  IconData _placeIcon() {
    if (mealLog.locationTag == 'home') return Icons.home_outlined;
    if (mealLog.locationTag != null) return Icons.star_outline;
    if (mealLog.restaurantId != null) return Icons.storefront_outlined;
    return Icons.place_outlined;
  }

  /// マップタブへ切り替えてその場所に寄る
  void _openInMap(
    BuildContext context,
    WidgetRef ref,
    double latitude,
    double longitude,
    String? label,
  ) {
    ref.read(mapFocusProvider.notifier).state = MapFocus(
      latitude: latitude,
      longitude: longitude,
      label: label,
    );
    // 詳細を閉じてホーム(マップタブ)へ戻る
    context.go('/');
  }

  Future<void> _copyText(BuildContext context, String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('コピーしました'), duration: Duration(seconds: 2)),
    );
  }
}
