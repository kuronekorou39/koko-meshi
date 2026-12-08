import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';

/// 初めて開いた人に一度だけ出すあいさつ。
///
/// 写真と撮った場所が一緒に残って地図に並ぶこと、位置情報は端末の外の
/// 開発者には渡らないこと、位置情報を切っていても記録には使えることを伝える。
/// 位置情報の許可を求めるのはこのあと(撮影かマップを開いたとき)なので、
/// 先に読んでもらえる。
Future<void> showWelcomeDialog(BuildContext context) => showDialog<void>(
  context: context,
  // 読まずに外を押して消えないように、ボタンでだけ閉じる
  barrierDismissible: false,
  builder: (context) => const _WelcomeDialog(),
);

class _WelcomeDialog extends StatelessWidget {
  const _WelcomeDialog();

  /// アイコンのキャラクター(assets/icon の元絵を切り詰めたもの)
  static const _mascot = 'assets/mascot.png';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tokens = KokoTokens.of(context);

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Image.asset(_mascot, height: 120),
              const SizedBox(height: 16),
              Text(
                'ダウンロードありがとう',
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                '撮った写真は撮った場所と一緒に記録されます。'
                '食べた場所はマップにピンで並びます。',
                style: TextStyle(
                  fontSize: 14,
                  height: 1.7,
                  color: scheme.onSurface,
                ),
              ),
              const SizedBox(height: 16),
              const _HowItWorks(),
              const SizedBox(height: 20),
              const _Point(
                icon: Icons.lock_outline,
                title: '位置情報はこのスマホの中だけ',
                body:
                    '記録した場所は端末の中にだけ保存されます。'
                    '開発者に送られることはありません。',
              ),
              const SizedBox(height: 14),
              const _Point(
                icon: Icons.location_off_outlined,
                title: '位置情報がオフでも使えます',
                body:
                    '地図に出ないだけで記録はそのまま残ります。'
                    'メシログとして使えます。',
              ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('はじめる'),
              ),
              const SizedBox(height: 4),
              Text(
                '位置情報の許可はこのあと必要なときに尋ねます',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 11.5, color: tokens.textFaint),
              ),
            ],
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
