import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';

/// 初めて開いた人に一度だけ出すあいさつ。
///
/// 何ができるのか(撮った食事が地図に並ぶ)と、記録が外部に送られない
/// ことだけを短く伝える。位置情報の扱いは、このあと出す撮影ボタンの案内で
/// 伝える(撮るときに使うものなので、そこで読んだほうが結びつく)。
///
/// 枠 → キャラ → 上から文字の順に出す。動きを減らす設定の端末では
/// 最初から全部出しておく。
Future<void> showWelcomeDialog(BuildContext context) => showDialog<void>(
  context: context,
  // 読まずに外を押して消えないように、ボタンでだけ閉じる
  barrierDismissible: false,
  builder: (context) => const _WelcomeDialog(),
);

class _WelcomeDialog extends StatefulWidget {
  const _WelcomeDialog();

  @override
  State<_WelcomeDialog> createState() => _WelcomeDialogState();
}

class _WelcomeDialogState extends State<_WelcomeDialog>
    with SingleTickerProviderStateMixin {
  /// アイコンのキャラクター(assets/icon の元絵を切り詰めたもの)
  static const _mascot = 'assets/mascot.png';

  /// 枠が出てからボタンが出そろうまで
  static const _entrance = Duration(milliseconds: 1800);

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: _entrance,
  );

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

  Animation<double> _phase(double begin, double end, Curve curve) =>
      CurvedAnimation(
        parent: _controller,
        curve: Interval(begin, end, curve: curve),
      );

  /// 上から少し落ちてきて、浮かび上がる
  Widget _dropIn(double begin, Widget child) {
    final t = _phase(begin, begin + 0.24, Curves.easeOutCubic);
    return FadeTransition(
      opacity: t,
      child: SlideTransition(
        position: Tween(
          begin: const Offset(0, -0.5),
          end: Offset.zero,
        ).animate(t),
        child: child,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = KokoTokens.of(context);

    return ScaleTransition(
      scale: Tween(
        begin: 0.88,
        end: 1.0,
      ).animate(_phase(0, 0.25, Curves.easeOutBack)),
      child: Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // キャラは弾むように飛び出す
                ScaleTransition(
                  scale: _phase(0.12, 0.5, Curves.elasticOut),
                  child: Image.asset(_mascot, height: 120),
                ),
                const SizedBox(height: 16),
                _dropIn(
                  0.4,
                  Text(
                    'ダウンロードありがとう',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                _dropIn(
                  0.48,
                  Text(
                    '撮った食事がマップに並びます',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 14, color: tokens.textMuted),
                  ),
                ),
                const SizedBox(height: 20),
                _dropIn(0.56, const _HowItWorks()),
                const SizedBox(height: 20),
                _dropIn(
                  0.64,
                  const _Point(
                    icon: Icons.lock_outline,
                    title: '記録はこのスマホの中だけ',
                    body: '記録も写真も外部には送られません',
                  ),
                ),
                const SizedBox(height: 24),
                _dropIn(
                  0.76,
                  FilledButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('はじめる'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 写真 + 場所 → マップ の図
class _HowItWorks extends StatelessWidget {
  const _HowItWorks();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = KokoTokens.of(context);

    Widget step(IconData icon, String label, Color color) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.14),
            shape: BoxShape.circle,
          ),
          child: Icon(icon, color: color),
        ),
        const SizedBox(height: 6),
        Text(label, style: TextStyle(fontSize: 12, color: tokens.textMuted)),
      ],
    );

    Widget sign(IconData icon) => Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Icon(icon, size: 18, color: tokens.textFaint),
    );

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        step(Icons.photo_camera_outlined, '写真', scheme.primary),
        sign(Icons.add),
        step(Icons.place_outlined, '場所', scheme.secondary),
        sign(Icons.arrow_forward),
        step(Icons.map_outlined, 'マップ', scheme.tertiary),
      ],
    );
  }
}

/// アイコンと見出しと説明の1組
class _Point extends StatelessWidget {
  const _Point({required this.icon, required this.title, required this.body});

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = KokoTokens.of(context);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 22, color: scheme.secondary),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                body,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.6,
                  color: tokens.textMuted,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
