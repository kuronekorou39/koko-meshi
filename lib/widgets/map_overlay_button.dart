import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// 地図に重ねるボタン(視点切替・クリア・マイプレイス・現在地など)
class MapOverlayButton extends StatelessWidget {
  const MapOverlayButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.tooltip,
  });

  final IconData icon;
  final VoidCallback onTap;
  final String? tooltip;

  /// 地図の上に浮かせる部品の下地。暗い配色では面の色だと地図に沈むので、
  /// 一段明るい面にする
  static Color backgroundOf(ThemeData theme) =>
      theme.brightness == Brightness.light
      ? theme.colorScheme.surface
      : theme.colorScheme.surfaceContainerHigh;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = KokoTokens.of(context);
    final button = Material(
      color: backgroundOf(theme),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: tokens.hairline, width: 0.8),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Icon(icon, size: 22, color: theme.colorScheme.onSurface),
        ),
      ),
    );
    final message = tooltip;
    if (message == null) return button;
    return Tooltip(message: message, child: button);
  }
}

/// 「このエリアで検索」ボタン
class MapSearchButton extends StatelessWidget {
  const MapSearchButton({
    super.key,
    required this.searching,
    required this.narrowed,
    required this.onTap,
  });

  /// 検索中か。検索中は押せない
  final bool searching;

  /// 検索の条件を絞っているか。絞っているときは、それが効いていることを見せる
  final bool narrowed;

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = KokoTokens.of(context);
    return Material(
      color: MapOverlayButton.backgroundOf(theme),
      shape: StadiumBorder(
        side: BorderSide(color: tokens.hairline, width: 0.8),
      ),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: searching ? null : onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (searching)
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                Icon(Icons.search, size: 18, color: theme.colorScheme.primary),
              const SizedBox(width: 8),
              Text(
                searching ? '検索中…' : 'このエリアで検索',
                style: theme.textTheme.labelLarge,
              ),
              if (!searching && narrowed) ...[
                const SizedBox(width: 6),
                Icon(
                  Icons.filter_alt,
                  size: 15,
                  color: theme.colorScheme.primary,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
