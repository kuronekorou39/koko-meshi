import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/app_settings_providers.dart';
import '../../services/ai_log.dart';
import '../../services/app_settings_service.dart';
import '../../services/device_capability.dart';
import '../../services/gemma_download_manager.dart';
import '../../services/gemma_ondevice_service.dart';
import '../../theme/app_theme.dart';
import 'jubako.dart';
import 'settings_widgets.dart';

/// AIの升(いちばん大きい升)。自動解析の入り切りと、モデルの状態
class AiTile extends ConsumerWidget {
  const AiTile({super.key});

  /// 中身を崩さずに組める最小の大きさ
  static const _minContentSize = Size(210, 320);

  /// AIで自動解析するか(= 端末内Gemmaを使うか)。オンに戻すと、オフの間に
  /// 溜まった写真の解析が始まる
  Future<void> _setEnabled(WidgetRef ref, bool enabled) => ref
      .read(aiModeProvider.notifier)
      .set(enabled ? AiAnalysisMode.onDevice : AiAnalysisMode.off);

  Future<void> _download(BuildContext context) async {
    try {
      await GemmaDownloadManager.instance.download(GemmaModelKind.e2b);
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('モデルのダウンロードに失敗しました: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rice = JubakoColors.of(context).rice;
    final supported = DeviceCapability.onDeviceAi;
    final aiEnabled = ref.watch(aiModeProvider) == AiAnalysisMode.onDevice;

    // 白いご飯の升。入っているときだけ真ん中に梅干しを置く(日の丸弁当)
    return BentoTile(
      minContentSize: _minContentSize,
      color: rice.color,
      onTap: supported ? () => _setEnabled(ref, !aiEnabled) : null,
      child: OnFood(
        food: rice,
        child: Builder(
          builder: (context) =>
              _content(context, ref, supported: supported, enabled: aiEnabled),
        ),
      ),
    );
  }

  Widget _content(
    BuildContext context,
    WidgetRef ref, {
    required bool supported,
    required bool enabled,
  }) {
    // 字の色は、使えない端末で薄くするほかはご飯の升の色(OnFood)に任せる
    final tokens = KokoTokens.of(context);
    final on = supported && enabled;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              supported ? Icons.auto_awesome : Icons.phonelink_off,
              size: 28,
              color: supported ? null : tokens.textFaint,
            ),
            const Spacer(),
            if (supported)
              Switch(
                value: enabled,
                onChanged: (enabled) => _setEnabled(ref, enabled),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          'AIで自動解析',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.w800,
            color: supported ? null : tokens.textFaint,
          ),
        ),
        const SizedBox(height: 4),
        // 何ができるかは料理名が出れば分かる。ここで言う価値があるのは
        // 「スマホの外に出ない・お金がかからない」の一点だけなので、それだけ残す。
        // 動かない端末では、3GB落としてから気づかせないよう理由だけ書く
        Text(
          supported ? 'このスマホの中だけで動作・無料' : 'この端末では使えません（64bit端末のみ対応）',
          style: TextStyle(fontSize: 12, color: tokens.textMuted),
        ),
        // 状態は升の底に寄せ、あいだに梅干しを置く
        Expanded(child: on ? const Umeboshi() : const SizedBox.shrink()),
        if (on) _ModelStatus(fg: null, onDownload: () => _download(context)),
        // オフの間だけ消せる。オンのまま消すと、次の解析で使えずに失敗する
        if (supported && !enabled) const _ModelDeleteLink(),
      ],
    );
  }
}

/// モデルのDL状態に応じた案内。進捗はGemmaDownloadManagerが保持する
/// ので、DL中に画面を離れて戻っても復元される。
class _ModelStatus extends StatelessWidget {
  const _ModelStatus({required this.fg, required this.onDownload});

  /// 升の文字色(入っているときの色。null なら既定)
  final Color? fg;

  final VoidCallback onDownload;

  @override
  Widget build(BuildContext context) {
    final mgr = GemmaDownloadManager.instance;
    final tokens = KokoTokens.of(context);
    final scheme = Theme.of(context).colorScheme;
    final small = TextStyle(fontSize: 12, color: fg);

    return ValueListenableBuilder<GemmaDownloadState>(
      valueListenable: mgr.stateOf(GemmaModelKind.e2b),
      builder: (context, dl, _) {
        if (dl.downloading) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: dl.progress / 100,
                  minHeight: 6,
                ),
              ),
              const SizedBox(height: 8),
              Text.rich(
                TextSpan(
                  children: [
                    const TextSpan(text: 'ダウンロード中 '),
                    TextSpan(
                      text: '${dl.progress}%',
                      style: tokens.numeral.copyWith(fontSize: 12, color: fg),
                    ),
                  ],
                ),
                style: small,
              ),
            ],
          );
        }
        return ValueListenableBuilder<bool?>(
          valueListenable: mgr.installedOf(GemmaModelKind.e2b),
          builder: (context, installed, _) {
            const model = GemmaModelKind.e2b;
            if (installed == true) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  _AiLogLink(fg: fg),
                  Row(
                    children: [
                      Icon(Icons.check_circle, size: 15, color: fg),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          model.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: small,
                        ),
                      ),
                    ],
                  ),
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                // 何を、どこから、どれだけ落とすのか。数GBを落とさせる
                // 前に、これだけは見せておく
                Text(
                  '${model.label}・${model.approxSize}\n'
                  '${Uri.parse(model.url).host} から取得',
                  style: small,
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: onDownload,
                    icon: const Icon(Icons.download_outlined, size: 18),
                    label: const Text('ダウンロード'),
                  ),
                ),
                const SizedBox(height: 4),
                Text('Wi-Fi 推奨', style: small),
                // 失敗したことだけを升に出し、詳細(HTTPコード等)は押して
                // 全文を読めるようにする。升は送れないので長文を置けないが、
                // 実機で原因を読む手段は残す(パッケージ側のログは
                // リリースビルドでは消えている)
                if (dl.error case final error?)
                  TextButton.icon(
                    onPressed: () => _showDownloadError(context, error),
                    style: TextButton.styleFrom(
                      foregroundColor: scheme.error,
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    icon: const Icon(Icons.error_outline, size: 16),
                    label: const Text(
                      '失敗しました（詳細）',
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                _AiLogLink(fg: fg),
              ],
            );
          },
        );
      },
    );
  }
}

/// AIをオフにしている間、入っているモデルを消して容量を空ける入口。
/// 入っていない・ダウンロード中なら出さない
class _ModelDeleteLink extends StatelessWidget {
  const _ModelDeleteLink();

  static const _model = GemmaModelKind.e2b;

  Future<void> _delete(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('AIのモデルを削除しますか？'),
        content: Text(
          '${_model.approxSize}空きます。記録やこれまでの解析結果は消えません。\n'
          'AIをまた使うときは、ダウンロードし直します。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('やめる'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('削除する'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await GemmaDownloadManager.instance.uninstall(_model);
      messenger.showSnackBar(const SnackBar(content: Text('AIのモデルを削除しました')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('モデルを削除できませんでした: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final mgr = GemmaDownloadManager.instance;
    final tokens = KokoTokens.of(context);
    return ValueListenableBuilder<GemmaDownloadState>(
      valueListenable: mgr.stateOf(_model),
      builder: (context, dl, _) => ValueListenableBuilder<bool?>(
        valueListenable: mgr.installedOf(_model),
        builder: (context, installed, _) {
          if (dl.downloading || installed != true) {
            return const SizedBox.shrink();
          }
          return TextButton.icon(
            onPressed: () => _delete(context),
            style: TextButton.styleFrom(
              foregroundColor: tokens.textMuted,
              padding: const EdgeInsets.symmetric(horizontal: 4),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            icon: const Icon(Icons.delete_outline, size: 16),
            label: Text(
              'モデルを削除（${_model.approxSize}）',
              style: const TextStyle(fontSize: 12),
            ),
          );
        },
      ),
    );
  }
}

/// ダウンロードの失敗の全文。コピーして貼れるようにしておく
void _showDownloadError(BuildContext context, String error) {
  showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('ダウンロードに失敗しました'),
      content: SingleChildScrollView(
        child: SelectableText(
          error,
          style: const TextStyle(fontSize: 12, height: 1.5),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('閉じる'),
        ),
      ],
    ),
  );
}

/// AIの経過ログへの入口。記録が無いうちは出さない
class _AiLogLink extends StatelessWidget {
  const _AiLogLink({required this.fg});

  final Color? fg;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: AiLog.instance.revision,
      builder: (context, _, child) {
        if (AiLog.instance.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: TextButton.icon(
            onPressed: () => _showAiLog(context),
            style: TextButton.styleFrom(
              foregroundColor: fg,
              padding: const EdgeInsets.symmetric(horizontal: 4),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            icon: const Icon(Icons.receipt_long_outlined, size: 16),
            label: const Text('AIの記録', style: TextStyle(fontSize: 12)),
          ),
        );
      },
    );
  }
}

/// AIの経過ログ(DL・ロード・解析)を見せる。
/// iOS実機ではPCからログを読めないので、ここからコピーして貼れることが
/// 唯一の切り分け手段になる
void _showAiLog(BuildContext context) {
  showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('AIの記録'),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: SelectableText(
            AiLog.instance.text,
            style: const TextStyle(fontSize: 11, height: 1.5),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () {
            AiLog.instance.clear();
            Navigator.pop(context);
          },
          child: const Text('消す'),
        ),
        TextButton(
          onPressed: () async {
            // ダイアログを閉じるとこの context は無効になるので、
            // スナックバー用の messenger は await の前に掴んでおく
            final messenger = ScaffoldMessenger.of(context);
            final navigator = Navigator.of(context);
            await Clipboard.setData(ClipboardData(text: AiLog.instance.text));
            navigator.pop();
            messenger.showSnackBar(const SnackBar(content: Text('記録をコピーしました')));
          },
          child: const Text('コピー'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('閉じる'),
        ),
      ],
    ),
  );
}
