import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../config/constants.dart';
import '../../providers/app_settings_providers.dart';
import '../../providers/update_providers.dart';
import '../../services/app_settings_service.dart';
import '../../theme/app_theme.dart';
import 'debug_settings_screen.dart';

/// 箱の外の1行(バージョン・更新・このアプリについて)
class SettingsFooter extends ConsumerStatefulWidget {
  const SettingsFooter({super.key});

  @override
  ConsumerState<SettingsFooter> createState() => _SettingsFooterState();
}

class _SettingsFooterState extends ConsumerState<SettingsFooter> {
  /// デバッグを出すのに要る、バージョンの連続タップの回数
  static const _unlockTaps = 5;

  /// タップの間がこれより空いたら数え直す
  static const _tapWindow = Duration(milliseconds: 600);

  String _appVersion = '';
  int _taps = 0;
  Timer? _tapReset;

  @override
  void initState() {
    super.initState();
    _loadVersion();
  }

  @override
  void dispose() {
    _tapReset?.cancel();
    super.dispose();
  }

  Future<void> _loadVersion() async {
    final info = await PackageInfo.fromPlatform();
    if (mounted) setState(() => _appVersion = info.version);
  }

  /// 間隔を置かずに問い合わせる。出ていなければそう伝える。
  /// 問い合わせられなかったときは「最新です」と言わない
  Future<void> _checkUpdateNow() async {
    final update = await ref.read(appUpdateProvider.notifier).checkNow();
    if (!mounted || update != null) return;
    final failed = ref.read(appUpdateProvider).hasError;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(failed ? '更新を確認できませんでした（通信を確かめてください）' : 'お使いのバージョンが最新です'),
      ),
    );
  }

  /// バージョンを続けて5回タップすると、デバッグの入口を出す
  /// (u2b-loop・OmniVerse と同じ。押した見た目は出さない)
  Future<void> _onVersionTap() async {
    if (!debugModeAvailable || AppSettings.debugMode) return;
    _tapReset?.cancel();
    _tapReset = Timer(_tapWindow, () => _taps = 0);
    if (++_taps < _unlockTaps) return;
    _taps = 0;
    await AppSettings.setDebugMode(true);
    if (!mounted) return;
    // デバッグを出している間だけ効く設定(試作の機能)を読み直す
    ref.read(funFeaturesProvider.notifier).state = AppSettings.funFeatures;
    setState(() {});
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('デバッグを出しました')));
  }

  Future<void> _openDebug() async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const DebugSettingsScreen()),
    );
    // 隠した・テスト版を切り替えたのを、この行にも映す
    if (mounted) setState(() {});
  }

  /// プライバシーポリシーとライセンスの入口。ポリシーはストアの審査で
  /// アプリの中から辿れることを求められる。ライセンスには同梱フォントの
  /// OFL も出る(main で登録している)
  void _showAbout() {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('${AppConstants.appName} v$_appVersion'),
        contentPadding: const EdgeInsets.fromLTRB(8, 16, 8, 0),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.privacy_tip_outlined),
              title: const Text('プライバシーポリシー'),
              trailing: const Icon(Icons.open_in_new, size: 18),
              onTap: () => launchUrl(
                Uri.parse(AppConstants.privacyPolicyUrl),
                mode: LaunchMode.externalApplication,
              ),
            ),
            ListTile(
              leading: const Icon(Icons.description_outlined),
              title: const Text('ライセンス'),
              onTap: () => showLicensePage(
                context: context,
                applicationName: AppConstants.appName,
                applicationVersion: 'v$_appVersion',
                applicationLegalese: '© rou39',
              ),
            ),
          ],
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

  @override
  Widget build(BuildContext context) {
    final tokens = KokoTokens.of(context);
    final updateState = ref.watch(appUpdateProvider);
    final update = updateState.valueOrNull;
    final checking = updateState.isLoading;
    final linkStyle = TextButton.styleFrom(
      textStyle: const TextStyle(fontSize: 12),
      visualDensity: VisualDensity.compact,
    );

    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _onVersionTap,
            child: Text(
              AppSettings.includeBetaUpdates
                  ? 'ココメシ v$_appVersion（テスト版も受け取る）'
                  : 'ココメシ v$_appVersion',
              style: TextStyle(fontSize: 12, color: tokens.textFaint),
            ),
          ),
          const SizedBox(width: 4),
          // ストア配布ではないので、更新は自分から知らせるしかない
          if (update != null)
            TextButton.icon(
              style: linkStyle,
              onPressed: () => launchUrl(
                Uri.parse(update.url),
                mode: LaunchMode.externalApplication,
              ),
              icon: const Icon(Icons.system_update_alt, size: 16),
              label: Text('${update.label} が出ています'),
            )
          else
            TextButton(
              style: linkStyle,
              onPressed: checking ? null : _checkUpdateNow,
              child: Text(checking ? '確認中…' : '更新を確認'),
            ),
          TextButton(
            style: linkStyle,
            onPressed: _showAbout,
            child: const Text('このアプリについて'),
          ),
          if (debugModeAvailable && AppSettings.debugMode)
            TextButton(
              style: linkStyle,
              onPressed: _openDebug,
              child: const Text('デバッグ'),
            ),
        ],
      ),
    );
  }
}
