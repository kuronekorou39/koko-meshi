import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// 画面の一か所だけを明るく残して、そこが何かを一言で伝える。
///
/// どこを押しても閉じる。説明を読ませるためのもので、操作を強制しない
/// (囲んだ先を押しても、その機能は動かさずに閉じるだけ)。
///
/// 画面が出た直後には出さない。まず画面そのものを見てもらい、[delay] だけ
/// 置いてからゆっくり浮かび上がらせる。囲んだ相手からは波紋を何度か広げて
/// 目を引き、吹き出しは少し遅れて弾むように出す。
///
/// 待っている間に別の画面が上に載ったときや、[targetKey] の相手が画面に
/// 無いとき、[stillWanted] が false を返したとき(同じ画面の中で別のタブへ
/// 移ったなど)は、何もせず false を返す。
Future<bool> showCoachMark(
  BuildContext context, {
  required GlobalKey targetKey,
  required String message,
  Duration delay = const Duration(seconds: 2),
  bool Function()? stillWanted,
}) async {
  if (delay > Duration.zero) await Future<void>.delayed(delay);
  if (!context.mounted || ModalRoute.of(context)?.isCurrent != true) {
    return false;
  }
  // タブは重ねて持っているので、隠れたタブの相手も画面にあるように見える
  if (stillWanted != null && !stillWanted()) return false;

  final box = targetKey.currentContext?.findRenderObject() as RenderBox?;
  if (box == null || !box.attached || !box.hasSize) return false;
  final target = box.localToGlobal(Offset.zero) & box.size;

  await Navigator.of(context, rootNavigator: true).push(
    PageRouteBuilder<void>(
      opaque: false,
      transitionDuration: const Duration(milliseconds: 500),
      reverseTransitionDuration: const Duration(milliseconds: 200),
      pageBuilder: (context, animation, secondaryAnimation) => FadeTransition(
        opacity: animation,
        child: _CoachMarkOverlay(target: target, message: message),
      ),
    ),
  );
  return true;
}

class _CoachMarkOverlay extends StatefulWidget {
  const _CoachMarkOverlay({required this.target, required this.message});

  final Rect target;
  final String message;

  @override
  State<_CoachMarkOverlay> createState() => _CoachMarkOverlayState();
}

class _CoachMarkOverlayState extends State<_CoachMarkOverlay>
    with SingleTickerProviderStateMixin {
  /// 相手のまわりに空ける余白
  static const double _holePadding = 8;

  /// 相手と吹き出しの間
  static const double _gap = 12;

  /// 波紋ひとつの長さと、広げる回数。広げ終えたら輪だけ残して止める
  /// (ずっと動かすと吹き出しを読む邪魔になる)
  static const _pulse = Duration(milliseconds: 1200);
  static const _pulses = 3;

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: _pulse * _pulses,
  );

  /// 吹き出しは暗幕が降りてから出す(開いてからのミリ秒)
  static const double _bubbleStart = 250;
  static const double _bubbleEnd = 700;

  Animation<double> _bubble(Curve curve) {
    final total = (_pulse * _pulses).inMilliseconds;
    return CurvedAnimation(
      parent: _controller,
      curve: Interval(_bubbleStart / total, _bubbleEnd / total, curve: curve),
    );
  }

  // 弾む動きは1を超えるので、大きさにだけ使う(濃さは1を超えられない)
  late final Animation<double> _bubbleFade = _bubble(Curves.easeOut);
  late final Animation<double> _bubbleScale = Tween(
    begin: 0.85,
    end: 1.0,
  ).animate(_bubble(Curves.easeOutBack));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_controller.isAnimating || _controller.isCompleted) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
    } else {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = KokoTokens.of(context);
    final hole = widget.target.inflate(_holePadding);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => Navigator.of(context).pop(),
      child: Material(
        type: MaterialType.transparency,
        child: Stack(
          children: [
            Positioned.fill(
              child: AnimatedBuilder(
                animation: _controller,
                builder: (context, _) => CustomPaint(
                  painter: _SpotlightPainter(
                    hole: hole,
                    scrim: scheme.scrim.withValues(alpha: 0.6),
                    ring: scheme.primary,
                    ripple: _controller.isCompleted
                        ? null
                        : (_controller.value * _pulses) % 1,
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: CustomSingleChildLayout(
                delegate: _BubbleLayout(
                  hole: hole,
                  gap: _gap,
                  safeArea: MediaQuery.paddingOf(context),
                ),
                child: FadeTransition(
                  opacity: _bubbleFade,
                  child: ScaleTransition(
                    scale: _bubbleScale,
                    child: Container(
                      constraints: const BoxConstraints(maxWidth: 280),
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
                      decoration: BoxDecoration(
                        color: scheme.surface,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: tokens.hairline),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              widget.message,
                              style: TextStyle(
                                fontSize: 14,
                                height: 1.6,
                                color: scheme.onSurface,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () => Navigator.of(context).pop(),
                            child: const Text('OK'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 全面を暗くして、相手のところだけくり抜く
class _SpotlightPainter extends CustomPainter {
  _SpotlightPainter({
    required this.hole,
    required this.scrim,
    required this.ring,
    this.ripple,
  });

  final Rect hole;
  final Color scrim;
  final Color ring;

  /// 波紋の進み具合(0〜1)。null なら描かない
  final double? ripple;

  /// 波紋が輪から離れる最大の幅
  static const double _rippleSpread = 18;

  @override
  void paint(Canvas canvas, Size size) {
    // 丸いボタンは丸く、横長のものは角丸で囲む
    final shape = RRect.fromRectAndRadius(
      hole,
      Radius.circular(hole.shortestSide / 2),
    );
    canvas.drawPath(
      Path.combine(
        PathOperation.difference,
        Path()..addRect(Offset.zero & size),
        Path()..addRRect(shape),
      ),
      Paint()..color = scrim,
    );
    canvas.drawRRect(
      shape,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = ring,
    );

    final t = ripple;
    if (t == null) return;
    final spread = Curves.easeOut.transform(t) * _rippleSpread;
    final wave = hole.inflate(spread);
    canvas.drawRRect(
      RRect.fromRectAndRadius(wave, Radius.circular(wave.shortestSide / 2)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3 * (1 - t) + 1
        ..color = ring.withValues(alpha: 1 - t),
    );
  }

  @override
  bool shouldRepaint(_SpotlightPainter old) =>
      old.hole != hole ||
      old.scrim != scrim ||
      old.ring != ring ||
      old.ripple != ripple;
}

/// 吹き出しを相手の上か下の、広く空いているほうに置く。
/// 横は相手の中心に合わせ、画面からはみ出すぶんだけ内側へ寄せる。
class _BubbleLayout extends SingleChildLayoutDelegate {
  _BubbleLayout({
    required this.hole,
    required this.gap,
    required this.safeArea,
  });

  final Rect hole;
  final double gap;

  /// ノッチやホームバーの分。吹き出しがここに掛からないようにする
  final EdgeInsets safeArea;

  static const double _screenMargin = 16;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(maxWidth: constraints.maxWidth - _screenMargin * 2);

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final maxX = size.width - childSize.width - _screenMargin;
    final x = (hole.center.dx - childSize.width / 2).clamp(
      _screenMargin,
      maxX < _screenMargin ? _screenMargin : maxX,
    );
    final below = hole.center.dy < size.height / 2;
    final y = below ? hole.bottom + gap : hole.top - gap - childSize.height;
    final maxY = size.height - safeArea.bottom - childSize.height;
    return Offset(
      x,
      y.clamp(safeArea.top, maxY < safeArea.top ? safeArea.top : maxY),
    );
  }

  @override
  bool shouldRelayout(_BubbleLayout old) =>
      old.hole != hole || old.gap != gap || old.safeArea != safeArea;
}
