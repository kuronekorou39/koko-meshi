import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../models/meal_log.dart';
import '../../../models/meal_photo.dart';
import '../../../services/places_service.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/cached_photo_image.dart';
import '../../../widgets/meal_grid_tile.dart';
import 'map_meal_groups.dart';

/// 記録のシートを開いた直後の高さと、引き上げきったときの高さ(画面に対する割合)
const double mapSheetPeekSize = 0.36;
const double mapSheetFullSize = 0.92;

/// 横向きで記録を出す左の欄の幅
const double mapSidePanelWidth = 340;

/// ピンを押したときにシートへ出すもの
sealed class MapSheetContent {
  const MapSheetContent();

  /// 記録のシートを見分けるキー。記録を読み直したあと、開いているシートを
  /// 新しい中身に差し替えるのに使う。検索した店のシートには無い
  String? get key;
}

/// 1件で立てたピンの記録
class MealSheet extends MapSheetContent {
  const MealSheet({required this.key, required this.log, required this.photos});

  @override
  final String key;
  final MealLog log;
  final List<MealPhoto> photos;
}

/// まとめた記録(マイプレイスのピン、または地図を引いて束ねたピン)
class GroupSheet extends MapSheetContent {
  const GroupSheet({
    required this.key,
    required this.name,
    required this.meals,
  });

  @override
  final String key;

  /// シートの見出し(マイプレイスの名前、束ねたピンなら「この辺りの記録」)
  final String name;
  final List<MealLogWithPhotos> meals;
}

/// 検索で見つけた店
class PlaceSheet extends MapSheetContent {
  const PlaceSheet(this.place);

  final PlaceInfo place;

  @override
  String? get key => null;
}

/// 縦向き: 下から出るシート。上へ引くと広がり、下へ引ききると閉じる
class MapRecordSheet extends StatelessWidget {
  const MapRecordSheet({
    super.key,
    required this.content,
    required this.controller,
    required this.asGrid,
    required this.onToggleGrid,
    required this.onClose,
  });

  final MapSheetContent content;
  final DraggableScrollableController controller;

  /// まとめた記録を写真のタイルで並べるか(false なら行の一覧)
  final bool asGrid;
  final VoidCallback onToggleGrid;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = KokoTokens.of(context);

    return NotificationListener<DraggableScrollableNotification>(
      onNotification: (notification) {
        if (notification.extent <= 0.02) {
          // 通知はレイアウトの途中で届くので、閉じるのは次のフレームに回す
          WidgetsBinding.instance.addPostFrameCallback((_) => onClose());
        }
        return false;
      },
      child: DraggableScrollableSheet(
        controller: controller,
        initialChildSize: mapSheetPeekSize,
        minChildSize: 0,
        maxChildSize: mapSheetFullSize,
        snap: true,
        snapSizes: const [mapSheetPeekSize],
        builder: (context, scrollController) => Material(
          color: theme.colorScheme.surface,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
            side: BorderSide(color: tokens.hairline, width: 0.8),
          ),
          child: _SheetScrollView(
            content: content,
            scrollController: scrollController,
            showHandle: true,
            asGrid: asGrid,
            onToggleGrid: onToggleGrid,
            onClose: onClose,
          ),
        ),
      ),
    );
  }
}

/// 横向き: 左の欄。地図の高さを削らずに、記録を縦いっぱいに並べる
class MapRecordPanel extends StatelessWidget {
  const MapRecordPanel({
    super.key,
    required this.content,
    required this.asGrid,
    required this.onToggleGrid,
    required this.onClose,
  });

  final MapSheetContent content;
  final bool asGrid;
  final VoidCallback onToggleGrid;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = KokoTokens.of(context);

    return Material(
      color: theme.colorScheme.surface,
      shape: Border(right: BorderSide(color: tokens.hairline, width: 0.8)),
      child: _SheetScrollView(
        content: content,
        showHandle: false,
        asGrid: asGrid,
        onToggleGrid: onToggleGrid,
        onClose: onClose,
      ),
    );
  }
}

/// シートの中身。見出しは上に留め、その下が送れる。
/// 見出しも送りの一部なので、縦向きではここを掴んでシートを引ける。
class _SheetScrollView extends StatelessWidget {
  const _SheetScrollView({
    required this.content,
    this.scrollController,
    required this.showHandle,
    required this.asGrid,
    required this.onToggleGrid,
    required this.onClose,
  });

  final MapSheetContent content;
  final ScrollController? scrollController;
  final bool showHandle;
  final bool asGrid;
  final VoidCallback onToggleGrid;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = KokoTokens.of(context);
    final content = this.content;
    final group = content is GroupSheet ? content : null;

    return CustomScrollView(
      controller: scrollController,
      slivers: [
        PinnedHeaderSliver(
          child: Material(
            color: theme.colorScheme.surface,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (showHandle)
                  Container(
                    margin: const EdgeInsets.only(top: 8),
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.outlineVariant,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.only(left: 16, right: 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: group != null
                            ? Text(
                                group.name,
                                style: theme.textTheme.titleMedium,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              )
                            : const SizedBox.shrink(),
                      ),
                      if (group != null) ...[
                        Text(
                          '${group.meals.length}件',
                          style: tokens.numeral.copyWith(
                            fontSize: 13,
                            color: tokens.textMuted,
                          ),
                        ),
                        IconButton(
                          icon: Icon(
                            asGrid
                                ? Icons.view_list_outlined
                                : Icons.grid_view_outlined,
                            size: 20,
                          ),
                          color: tokens.textMuted,
                          tooltip: asGrid ? '一覧で表示' : '写真で表示',
                          onPressed: onToggleGrid,
                        ),
                      ],
                      IconButton(
                        icon: const Icon(Icons.close, size: 20),
                        color: tokens.textMuted,
                        tooltip: '閉じる',
                        onPressed: onClose,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        switch (content) {
          GroupSheet(:final meals) => _GroupedMealSliver(
            items: meals,
            asGrid: asGrid,
          ),
          MealSheet(:final log, :final photos) => SliverToBoxAdapter(
            child: _MealContent(log: log, photos: photos),
          ),
          PlaceSheet(:final place) => SliverToBoxAdapter(
            child: _PlaceContent(place: place),
          ),
        },
        SliverToBoxAdapter(
          child: SizedBox(height: 8 + context.systemBottomInset),
        ),
      ],
    );
  }
}

/// 同じ場所の記録。行の一覧か、写真のタイルで並べる。
/// 詳細を開いてもシートは閉じない(戻ってきて続きを選べるように)。
class _GroupedMealSliver extends StatelessWidget {
  const _GroupedMealSliver({required this.items, required this.asGrid});

  final List<MealLogWithPhotos> items;
  final bool asGrid;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = KokoTokens.of(context);

    if (asGrid) {
      return SliverPadding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
        sliver: SliverGrid.builder(
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 180,
            crossAxisSpacing: 8,
            mainAxisSpacing: 8,
          ),
          itemCount: items.length,
          itemBuilder: (context, index) {
            final item = items[index];
            return MealGridTile(
              key: ValueKey(item.log.id),
              mealLog: item.log,
              photos: item.photos,
              onTap: () => context.push('/meal/${item.log.id}'),
            );
          },
        ),
      );
    }

    final dateFormat = DateFormat('M/d (E) HH:mm', 'ja');
    return SliverList.builder(
      itemCount: items.length,
      itemBuilder: (context, index) {
        final item = items[index];
        final firstPhoto = item.photos.isNotEmpty ? item.photos.first : null;
        final menuName = item.photos
            .where((p) => p.displayName != null)
            .map((p) => p.displayName!)
            .join('、');

        return ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 16),
          leading: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: firstPhoto != null
                ? CachedPhotoImage(
                    localPath: firstPhoto.localPath,
                    thumbnailPath: firstPhoto.thumbnailUrl,
                    width: 48,
                    height: 48,
                    fullQuality: false,
                  )
                : Container(
                    width: 48,
                    height: 48,
                    color: tokens.photoPlaceholder,
                    child: Icon(
                      Icons.restaurant_outlined,
                      size: 24,
                      color: tokens.textFaint,
                    ),
                  ),
          ),
          title: Text(
            menuName.isNotEmpty ? menuName : item.log.mealType.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium,
          ),
          subtitle: Text(
            dateFormat.format(item.log.eatenAt),
            style: theme.textTheme.bodySmall,
          ),
          trailing: Icon(
            Icons.chevron_right,
            size: 20,
            color: tokens.textFaint,
          ),
          onTap: () => context.push('/meal/${item.log.id}'),
        );
      },
    );
  }
}

/// 1件で立てたピンの記録: 写真の列と、料理名・日時・詳細ボタン
class _MealContent extends StatelessWidget {
  const _MealContent({required this.log, required this.photos});

  final MealLog log;
  final List<MealPhoto> photos;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = KokoTokens.of(context);
    final dateFormat = DateFormat('M/d (E) HH:mm', 'ja');

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (photos.isNotEmpty)
          SizedBox(
            height: 120,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: photos.length,
              itemBuilder: (context, index) {
                final photo = photos[index];
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: CachedPhotoImage(
                      localPath: photo.localPath,
                      thumbnailPath: photo.thumbnailUrl,
                      width: 120,
                      height: 120,
                      fullQuality: false,
                    ),
                  ),
                );
              },
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (photos.any((p) => p.displayName != null))
                      Text(
                        photos
                            .where((p) => p.displayName != null)
                            .map((p) => p.displayName!)
                            .join('、'),
                        style: theme.textTheme.titleSmall,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      )
                    else
                      Text(
                        log.mealType.label,
                        style: theme.textTheme.titleSmall,
                      ),
                    const SizedBox(height: 4),
                    Text(
                      dateFormat.format(log.eatenAt),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: tokens.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              FilledButton.tonalIcon(
                onPressed: () => context.push('/meal/${log.id}'),
                icon: const Icon(Icons.open_in_new, size: 18),
                label: const Text('詳細'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 検索で見つけた店: 写真・名前・評価・住所と、Google マップで開くボタン
class _PlaceContent extends StatelessWidget {
  const _PlaceContent({required this.place});

  final PlaceInfo place;

  Future<void> _openInGoogleMaps() async {
    final url = Uri.parse(
      'https://www.google.com/maps/search/?api=1'
      '&query=${Uri.encodeComponent(place.name)}'
      '&query_place_id=${place.id}',
    );
    await launchUrl(url, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = KokoTokens.of(context);
    final photoUrl = place.photoUrl;
    final placeholder = Container(
      width: 80,
      height: 80,
      color: tokens.photoPlaceholder,
      child: Icon(Icons.restaurant_outlined, color: tokens.textFaint),
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // サムネ画像
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: photoUrl != null
                ? Image.network(
                    photoUrl,
                    width: 80,
                    height: 80,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => placeholder,
                  )
                : placeholder,
          ),
          const SizedBox(width: 12),
          // 店舗情報 + 詳細ボタン
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  place.name,
                  style: theme.textTheme.titleMedium,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 4),
                if (place.rating != null)
                  Row(
                    children: [
                      Icon(
                        Icons.star,
                        size: 16,
                        color: theme.colorScheme.tertiary,
                      ),
                      const SizedBox(width: 2),
                      Text(
                        place.rating!.toStringAsFixed(1),
                        style: tokens.numeral.copyWith(fontSize: 13),
                      ),
                      if (place.userRatingCount != null)
                        Text(
                          ' (${place.userRatingCount}件)',
                          style: tokens.numeral.copyWith(
                            fontSize: 12,
                            fontWeight: FontWeight.w400,
                            color: tokens.textMuted,
                          ),
                        ),
                    ],
                  ),
                const SizedBox(height: 4),
                if (place.address != null)
                  Text(
                    place.address!,
                    style: theme.textTheme.bodySmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton.tonalIcon(
                    onPressed: _openInGoogleMaps,
                    icon: const Icon(Icons.open_in_new, size: 18),
                    label: const Text('詳細'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
