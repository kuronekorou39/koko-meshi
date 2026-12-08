import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';

/// 設定画面の升。弁当箱の仕切りのひとつで、押せる大きなボタンでもある。
///
/// 設定は画面を送らずに全部を見せるので、升の大きさは画面しだいで決まる。
/// 升が [minContentSize] より小さくなったら、中身をはみ出させずに全体を
/// 縮めて収める(背の低い横向きや、文字を大きくしている端末のため)。
class BentoTile extends StatelessWidget {
  const BentoTile({
    super.key,
    required this.child,
    required this.minContentSize,
    this.onTap,
    this.color,
  }) : outlined = false,
       borderColor = null;

  /// 押しても何も起きない、見せるだけの升。地を塗らずに枠線だけにして、
  /// ボタンに見えないようにする
  const BentoTile.outlined({
    super.key,
    required this.child,
    required this.minContentSize,
    this.borderColor,
  }) : onTap = null,
       color = null,
       outlined = true;

  final Widget child;

  /// 中身を崩さずに組める最小の大きさ(余白を含む)
  final Size minContentSize;

  final VoidCallback? onTap;

  /// 升の地の色。null ならカードの色
  final Color? color;

  /// 枠線だけの升か([BentoTile.outlined])
  final bool outlined;

  /// 枠線だけの升の線の色。null なら輪郭の色
  final Color? borderColor;

  /// 升どうし・升と箱の間のすき間
  static const double gap = 8;

  /// 小さい升(アイコンと名前だけ)の中身を崩さずに組める最小の大きさ
  static const smallMinSize = Size(108, 112);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = KokoTokens.of(context);

    return Material(
      color: outlined
          ? Colors.transparent
          : color ??
                theme.cardTheme.color ??
                theme.colorScheme.surfaceContainerLow,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: outlined
            ? BorderSide(
                color: borderColor ?? theme.colorScheme.outline,
                width: 1,
              )
            : BorderSide(color: tokens.hairline, width: 0.8),
      ),
      child: InkWell(
        onTap: onTap,
        child: LayoutBuilder(
          builder: (context, constraints) => FittedBox(
            fit: BoxFit.scaleDown,
            child: SizedBox(
              width: math.max(constraints.maxWidth, minContentSize.width),
              height: math.max(constraints.maxHeight, minContentSize.height),
              child: Padding(padding: const EdgeInsets.all(14), child: child),
            ),
          ),
        ),
      ),
    );
  }
}

/// 升の左上に置くアイコン
class BentoTileIcon extends StatelessWidget {
  const BentoTileIcon(this.icon, {super.key, this.color});

  final IconData icon;
  final Color? color;

  @override
  Widget build(BuildContext context) => Icon(icon, size: 22, color: color);
}

/// 升の名前
class BentoTileLabel extends StatelessWidget {
  const BentoTileLabel(this.text, {super.key, this.color});

  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) => Text(
    text,
    maxLines: 2,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(
      fontSize: 13.5,
      fontWeight: FontWeight.w700,
      height: 1.25,
      color: color,
    ),
  );
}

/// 押すたびに入り切りする升。入っているときは地の色を変えて見せる
class BentoToggleTile extends StatelessWidget {
  const BentoToggleTile({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = KokoTokens.of(context);
    final fg = value ? scheme.onSecondaryContainer : null;

    return Semantics(
      toggled: value,
      child: BentoTile(
        minContentSize: BentoTile.smallMinSize,
        color: value ? scheme.secondaryContainer : null,
        onTap: () => onChanged(!value),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                BentoTileIcon(icon, color: fg),
                const Spacer(),
                Text(
                  value ? 'ON' : 'OFF',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.8,
                    color: value ? fg : tokens.textFaint,
                  ),
                ),
              ],
            ),
            const Spacer(),
            BentoTileLabel(label, color: fg),
          ],
        ),
      ),
    );
  }
}
