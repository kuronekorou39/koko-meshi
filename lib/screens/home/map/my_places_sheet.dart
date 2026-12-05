import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../../database/local_database.dart';
import '../../../models/saved_place.dart';
import '../../../theme/app_theme.dart';
import '../place_editor_screen.dart';

/// マイプレイス(自宅1つ + お気に入り3つ)を見る・直すシート。
/// 「この場所に移動」を押したら、シートを閉じて [onMoveTo] を呼ぶ
Future<void> showMyPlacesSheet(
  BuildContext context, {
  required void Function(SavedPlace place) onMoveTo,
}) async {
  final places = await LocalDatabase.getSavedPlaces();
  if (!context.mounted) return;

  final home = places.where((p) => p.iconType == 'home').firstOrNull;
  final favorites = places.where((p) => p.iconType == 'favorite').toList();

  // スロット定義: 自宅1つ + お気に入り3つ
  final slots = <_PlaceSlot>[
    _PlaceSlot(
      label: '自宅',
      icon: home != null ? Icons.home : Icons.home_outlined,
      iconType: 'home',
      place: home,
    ),
    for (var i = 0; i < 3; i++)
      _PlaceSlot(
        label: 'お気に入り${i + 1}',
        icon: i < favorites.length ? Icons.star : Icons.star_outline,
        iconType: 'favorite',
        place: i < favorites.length ? favorites[i] : null,
      ),
  ];

  await showModalBottomSheet(
    context: context,
    builder: (sheetContext) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 8, 8),
            child: Row(
              children: [
                Text(
                  'マイプレイス',
                  style: Theme.of(sheetContext).textTheme.titleMedium,
                ),
                const Spacer(),
                IconButton(
                  icon: const Icon(Icons.close),
                  color: KokoTokens.of(sheetContext).textMuted,
                  onPressed: () => Navigator.pop(sheetContext),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          for (final slot in slots)
            _PlaceSlotTile(
              slot: slot,
              sheetContext: sheetContext,
              hostContext: context,
              onMoveTo: onMoveTo,
            ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
}

/// マイプレイスの枠。場所が決まっていなければ [place] は null
class _PlaceSlot {
  final String label;
  final IconData icon;

  /// 'home' か 'favorite'([SavedPlace.iconType])
  final String iconType;
  final SavedPlace? place;

  _PlaceSlot({
    required this.label,
    required this.icon,
    required this.iconType,
    this.place,
  });
}

class _PlaceSlotTile extends StatelessWidget {
  const _PlaceSlotTile({
    required this.slot,
    required this.sheetContext,
    required this.hostContext,
    required this.onMoveTo,
  });

  final _PlaceSlot slot;

  /// シート自身(閉じるのに使う)
  final BuildContext sheetContext;

  /// シートを開いた画面。編集画面を開いたり、保存を知らせたりするのに使う
  /// (シートは編集画面を開く前に閉じるので、シートの context では遅い)
  final BuildContext hostContext;
  final void Function(SavedPlace place) onMoveTo;

  /// 編集画面を開き、保存されたら差し替える
  Future<void> _edit() async {
    final place = slot.place;
    Navigator.pop(sheetContext);
    final result = await Navigator.push<SavedPlace>(
      hostContext,
      MaterialPageRoute(
        builder: (_) => PlaceEditorScreen(
          initialPosition: place != null
              ? LatLng(place.latitude, place.longitude)
              : null,
          initialName: place?.name ?? slot.label,
          iconType: slot.iconType,
          existingId: place?.id,
        ),
      ),
    );
    if (result == null) return;

    // 置き換える。作った日時は元のまま残す(場所の並びは作った順なので、
    // 作り直すと編集のたびに並びが入れ替わる)
    await LocalDatabase.insertSavedPlace(
      place == null
          ? result
          : SavedPlace(
              id: place.id,
              name: result.name,
              latitude: result.latitude,
              longitude: result.longitude,
              iconType: result.iconType,
              createdAt: place.createdAt,
            ),
    );

    if (hostContext.mounted) {
      ScaffoldMessenger.of(
        hostContext,
      ).showSnackBar(SnackBar(content: Text('「${result.name}」を保存しました')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = KokoTokens.of(context);
    final place = slot.place;

    return ListTile(
      leading: Icon(
        slot.icon,
        color: place != null
            ? Theme.of(context).colorScheme.primary
            : tokens.textFaint,
      ),
      title: Text(place?.name ?? slot.label),
      subtitle: place != null
          ? Text(
              '${place.latitude.toStringAsFixed(4)}, ${place.longitude.toStringAsFixed(4)}',
              style: tokens.numeral.copyWith(
                fontSize: 12,
                fontWeight: FontWeight.w400,
                color: tokens.textMuted,
              ),
            )
          : Text(
              '未設定',
              style: TextStyle(fontSize: 12.5, color: tokens.textFaint),
            ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          // その場所に移動
          if (place != null)
            IconButton(
              icon: const Icon(Icons.near_me_outlined, size: 22),
              tooltip: 'この場所に移動',
              onPressed: () {
                Navigator.pop(sheetContext);
                onMoveTo(place);
              },
            ),
          // 場所編集画面を開く
          IconButton(
            icon: Icon(
              place != null
                  ? Icons.edit_location_alt_outlined
                  : Icons.add_location_alt_outlined,
              size: 22,
            ),
            tooltip: place != null ? '場所を編集' : '場所を追加',
            onPressed: _edit,
          ),
        ],
      ),
    );
  }
}
