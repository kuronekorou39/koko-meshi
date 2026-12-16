import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../database/local_database.dart';
import '../../models/saved_place.dart';
import '../../providers/meal_providers.dart';
import '../../theme/app_theme.dart';
import 'jubako.dart';
import 'settings_widgets.dart';

/// 保存場所(マイプレイス)の升。件数を出し、押すと一覧を開く
class SavedPlacesTile extends ConsumerWidget {
  const SavedPlacesTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = KokoTokens.of(context);
    // 読めなくても設定は使える。そのときは0件として出す
    final count = ref.watch(savedPlacesProvider).valueOrNull?.length ?? 0;
    // 卵焼きの升
    final tamagoyaki = JubakoColors.of(context).tamagoyaki;

    return BentoTile(
      minContentSize: BentoTile.smallMinSize,
      color: tamagoyaki.color,
      onTap: () => showModalBottomSheet<void>(
        context: context,
        builder: (_) => const _SavedPlacesSheet(),
      ),
      child: OnFood(
        food: tamagoyaki,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const BentoTileIcon(Icons.bookmark_outline),
                const Spacer(),
                Text(
                  '$count',
                  style: tokens.numeral.copyWith(
                    fontSize: 20,
                    color: tamagoyaki.ink,
                  ),
                ),
              ],
            ),
            const Spacer(),
            const BentoTileLabel('保存場所'),
          ],
        ),
      ),
    );
  }
}

/// 保存した場所の一覧。登録はマップでするので、ここでは見ることと消すことだけ
class _SavedPlacesSheet extends ConsumerWidget {
  const _SavedPlacesSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = KokoTokens.of(context);
    // 消すと書き込みの知らせで読み直され、この一覧も描き直される
    final places = ref.watch(savedPlacesProvider).valueOrNull ?? const [];

    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (places.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'マップから登録できます',
                style: TextStyle(color: tokens.textMuted),
              ),
            ),
          for (final place in places)
            ListTile(
              leading: Icon(_iconFor(place.iconType)),
              title: Text(place.name),
              trailing: IconButton(
                icon: const Icon(Icons.delete_outline),
                tooltip: '削除',
                onPressed: () => _confirmDelete(context, place),
              ),
            ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  static IconData _iconFor(String iconType) => switch (iconType) {
    'home' => Icons.home_outlined,
    'favorite' => Icons.star_outline,
    _ => Icons.place_outlined,
  };

  Future<void> _confirmDelete(BuildContext context, SavedPlace place) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        final scheme = Theme.of(context).colorScheme;
        return AlertDialog(
          title: const Text('場所を削除'),
          content: Text('「${place.name}」を削除しますか？'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('キャンセル'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: scheme.error,
                foregroundColor: scheme.onError,
              ),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('削除'),
            ),
          ],
        );
      },
    );

    if (confirmed == true) await LocalDatabase.deleteSavedPlace(place.id);
  }
}
