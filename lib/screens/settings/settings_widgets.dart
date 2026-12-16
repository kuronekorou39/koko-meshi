import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import 'jubako.dart';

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
  });

  final Widget child;

  /// 中身を崩さずに組める最小の大きさ(余白を含む)
  final Size minContentSize;

  final VoidCallback? onTap;

  /// 升の地の色。null ならカードの色
  final Color? color;

  /// 升どうし・升と箱の間のすき間
  static const double gap = 8;

  /// 小さい升(アイコンと名前だけ)の中身を崩さずに組める最小の大きさ
  static const smallMinSize = Size(108, 124);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = KokoTokens.of(context);

    return Material(
      color:
          color ??
          theme.cardTheme.color ??
          theme.colorScheme.surfaceContainerLow,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: tokens.hairline, width: 0.8),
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

/// 小さい升の中身。アイコン・名前・添え書きを升の真ん中にひとかたまりで置く。
/// 隅に振り分けると、升が大きい画面ほど中身が散らばって見えるため
class BentoTileBody extends StatelessWidget {
  const BentoTileBody({
    super.key,
    required this.icon,
    required this.label,
    this.caption,
  });

  final IconData icon;
  final String label;

  /// 名前の下に添える小さな字(件数・入り切り・中身の例)
  final Widget? caption;

  @override
  Widget build(BuildContext context) {
    final caption = this.caption;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(icon, size: 30),
        const SizedBox(height: 10),
        Text(
          label,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            height: 1.25,
          ),
        ),
        if (caption != null) ...[
          const SizedBox(height: 4),
          DefaultTextStyle.merge(
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11.5,
              color: KokoTokens.of(context).textMuted,
            ),
            child: caption,
          ),
        ],
      ],
    );
  }
}

/// 押すたびに入り切りする升。青菜の升で、入っているときは青々とし、
/// 切ってあるときは色の抜けた茹ですぎの青菜にする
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
    final jubako = JubakoColors.of(context);
    final food = value ? jubako.greens : jubako.greensOff;

    return Semantics(
      toggled: value,
      child: BentoTile(
        minContentSize: BentoTile.smallMinSize,
        color: food.color,
        onTap: () => onChanged(!value),
        child: OnFood(
          food: food,
          child: BentoTileBody(
            icon: icon,
            label: label,
            caption: Text(
              value ? 'ON' : 'OFF',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.8,
                color: value ? food.ink : food.inkMuted,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
