import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../models/meal_log.dart';
import '../../../models/meal_photo.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/meal_grid_tile.dart';
import 'timeline_layout.dart';

/// 「7月17日 木曜日」形式のセクション見出し。
/// 高さは [TimelineLayout.dateHeaderHeight] に固定する(スクロール位置の
/// 計算とずらさないため)。
class TimelineDateHeader extends StatelessWidget {
  const TimelineDateHeader(this.day, {super.key});

  final DateTime day;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: TimelineLayout.dateHeaderHeight,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
        child: Text(
          DateFormat('M月d日 EEEE', 'ja').format(day),
          style: KokoTokens.of(context).sectionLabel,
        ),
      ),
    );
  }
}

/// 正方形タイルのグリッド(グリッド表示と、カレンダーの下の一覧で使う)。
/// テキストは写真の中(下部スクリム)に入れてあるので正方形でよい
class MealTileGrid extends StatelessWidget {
  const MealTileGrid({
    super.key,
    required this.logs,
    required this.photosByLog,
    required this.columns,
    this.controller,
  });

  final List<MealLog> logs;
  final Map<String, List<MealPhoto>> photosByLog;
  final int columns;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      controller: controller,
      padding: const EdgeInsets.fromLTRB(
        TimelineLayout.pagePadding,
        TimelineLayout.gridTopPadding,
        TimelineLayout.pagePadding,
        100,
      ),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: columns,
        crossAxisSpacing: TimelineLayout.tileSpacing,
        mainAxisSpacing: TimelineLayout.tileSpacing,
        childAspectRatio: 1,
      ),
      itemCount: logs.length,
      itemBuilder: (context, index) {
        final log = logs[index];
        return MealGridTile(
          key: ValueKey(log.id),
          mealLog: log,
          photos: photosByLog[log.id] ?? const [],
          onTap: () => context.push('/meal/${log.id}'),
        );
      },
    );
  }
}

/// まだ記録が無いときの一覧
class TimelineEmptyState extends StatelessWidget {
  const TimelineEmptyState({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = KokoTokens.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.restaurant_outlined, size: 56, color: tokens.textFaint),
            const SizedBox(height: 24),
            Text(
              'まだ記録がありません',
              style: theme.textTheme.titleMedium?.copyWith(
                color: tokens.textMuted,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              '下の撮影ボタンから、最初の食事を記録できます。',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: tokens.textFaint,
                height: 1.6,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
