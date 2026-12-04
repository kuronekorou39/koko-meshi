import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../providers/update_providers.dart';
import '../../../theme/app_theme.dart';

/// 新しいバージョンの知らせ。一覧のいちばん上に出す。
///
/// ストア配布ではないので、更新に気づく手段がアプリの中にしか無い。
/// ただし記録の邪魔をしたいわけではないので、閉じたらその版では出さない。
class UpdateBanner extends ConsumerWidget {
  const UpdateBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final update = ref.watch(appUpdateProvider).valueOrNull;
    if (update == null || update.dismissed) return const SizedBox.shrink();

    final tokens = KokoTokens.of(context);
    final scheme = Theme.of(context).colorScheme;

    return Material(
      color: scheme.primaryContainer,
      child: InkWell(
        onTap: () => launchUrl(
          Uri.parse(update.url),
          mode: LaunchMode.externalApplication,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
          child: Row(
            children: [
              Icon(
                Icons.system_update_alt,
                size: 18,
                color: scheme.onPrimaryContainer,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '新しいバージョン v${update.version} があります',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: scheme.onPrimaryContainer,
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close, size: 18),
                color: tokens.textMuted,
                tooltip: '閉じる',
                onPressed: () =>
                    ref.read(appUpdateProvider.notifier).dismiss(update),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
