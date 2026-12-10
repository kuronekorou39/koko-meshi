import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../config/constants.dart';
import '../../providers/app_settings_providers.dart';
import '../../providers/meal_providers.dart';
import '../../services/advice_button_rule.dart';
import '../../services/app_settings_service.dart';
import '../../services/storage_stats.dart';
import '../../theme/app_theme.dart';
import 'backup_section.dart';
import 'font_settings_screen.dart';

/// 詳細設定。めったに触らない項目を、設定の升を増やさずにここへまとめる
/// (バックアップ・フォント・分析ボタン・このアプリについて)
class AdvancedSettingsScreen extends ConsumerStatefulWidget {
  const AdvancedSettingsScreen({super.key});

  @override
  ConsumerState<AdvancedSettingsScreen> createState() =>
      _AdvancedSettingsScreenState();
}

class _AdvancedSettingsScreenState
    extends ConsumerState<AdvancedSettingsScreen> {
  /// バックアップを作る前に、ファイルのおよその大きさを伝えるため
  StorageStats? _stats;

  String _appVersion = '';

  @override
  void initState() {
    super.initState();
    _loadStats();
    _loadVersion();
  }

  Future<void> _loadStats() async {
    try {
      final stats = await StorageStats.load();
      if (mounted) setState(() => _stats = stats);
    } catch (e) {
      // 数えられなくても作成はできる(大きさを言わずに尋ねる)
      debugPrint('[AdvancedSettings] storage stats failed: $e');
    }
  }

  Future<void> _loadVersion() async {
    final info = await PackageInfo.fromPlatform();
    if (mounted) setState(() => _appVersion = info.version);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('詳細設定')),
      body: ListView(
        padding: EdgeInsets.fromLTRB(16, 8, 16, 24 + context.systemBottomInset),
        children: [
          const _SectionLabel('バックアップ'),
          BackupSection(stats: _stats, onRestored: _loadStats),
          const _SectionLabel('表示'),
          Card(
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              leading: const Icon(Icons.text_fields_outlined),
              title: const Text('フォント'),
              subtitle: Text(ref.watch(appFontProvider).label),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const FontSettingsScreen()),
              ),
            ),
          ),
          const _SectionLabel('分析'),
          const _AdviceButtonCard(),
          const _SectionLabel('このアプリについて'),
          // プライバシーポリシーはストアの審査でアプリの中から辿れることを
          // 求められる。ライセンスには同梱フォントの OFL も出る(main で登録)
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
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
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.description_outlined),
                  title: const Text('ライセンス'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => showLicensePage(
                    context: context,
                    applicationName: AppConstants.appName,
                    applicationVersion: 'v$_appVersion',
                    applicationLegalese: '© rou39',
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// カレンダーの「分析」ボタンを出すか。
///
/// 決めていない間は自動で、記録がそろうとオンに変わる。スイッチを触ったら
/// その値に固定し、「自動に戻す」で自動へ戻せる。
class _AdviceButtonCard extends ConsumerWidget {
  const _AdviceButtonCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final setting = ref.watch(adviceButtonProvider);
    final logs = ref.watch(mealLogsProvider).valueOrNull ?? const [];
    final shown = showAdviceButton(setting, logs);

    Future<void> set(bool? value) async {
      await AppSettings.setAdviceButton(value);
      ref.read(adviceButtonProvider.notifier).state = value;
    }

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          SwitchListTile(
            secondary: const Icon(Icons.auto_awesome_outlined),
            title: const Text('分析ボタンを出す'),
            subtitle: Text(
              setting == null
                  ? '記録が$adviceUnlockDays日分そろうと自動でオンになります'
                  : 'カレンダーの合計の右上に出ます',
            ),
            value: shown,
            onChanged: set,
          ),
          if (setting != null) ...[
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.autorenew),
              title: const Text('自動に戻す'),
              onTap: () => set(null),
            ),
          ],
        ],
      ),
    );
  }
}

/// 欄の上の小さな見出し
class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w700,
        color: KokoTokens.of(context).textMuted,
      ),
    ),
  );
}
