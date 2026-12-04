import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../config/constants.dart';
import '../../config/features.dart';
import '../../providers/update_providers.dart';
import '../../services/app_settings_service.dart';
import '../../theme/app_theme.dart';
import 'analysis_bench_screen.dart';

/// 箱の外の1行(バージョン・更新・このアプリについて)
class SettingsFooter extends ConsumerStatefulWidget {
  const SettingsFooter({super.key});

  @override
  ConsumerState<SettingsFooter> createState() => _SettingsFooterState();
}

class _SettingsFooterState extends ConsumerState<SettingsFooter> {
  String _appVersion = '';

  @override
  void initState() {
    super.initState();
    _loadVersion();
  }

  Future<void> _loadVersion() async {
    final info = await PackageInfo.fromPlatform();
    if (mounted) setState(() => _appVersion = info.version);
  }

  /// 間隔を置かずに問い合わせる。出ていなければそう伝える
  Future<void> _checkUpdateNow() async {
    final update = await ref.read(appUpdateProvider.notifier).checkNow();
    if (!mounted || update != null) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('お使いのバージョンが最新です')));
  }

  /// テスト版(全員に配る前の版)も更新として受け取るかを切り替える。
  ///
  /// 配る側が自分の端末で確かめるための設定で、ふつうの利用には要らない。
  /// 升を1つ使うほどのものではないので、バージョンの長押しに置く。
  /// テスト版の経路があるのは自前配布の Android だけ
  Future<void> _toggleBetaUpdates() async {
    if (!Platform.isAndroid) return;
    final enabled = !AppSettings.includeBetaUpdates;
    await AppSettings.setIncludeBetaUpdates(enabled);
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(enabled ? 'テスト版も受け取ります' : 'テスト版の受け取りをやめました')),
    );
    // 切り替えた結果をすぐ反映する(オフにしたらテスト版の知らせを消す)
    await _checkUpdateNow();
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
            onLongPress: _toggleBetaUpdates,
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
              label: Text('v${update.version} が出ています'),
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
          // プロンプト調整の効果を測るための計測画面。開発ビルド、または
          // 旗を立てたリリースビルド(実データで測るため)でだけ出す
          if (kDebugMode || AppFeatures.analysisBench)
            TextButton(
              style: linkStyle,
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const AnalysisBenchScreen()),
              ),
              child: const Text('解析ベンチ'),
            ),
        ],
      ),
    );
  }
}
