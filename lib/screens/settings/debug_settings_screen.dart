import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/app_settings_providers.dart';
import '../../providers/update_providers.dart';
import '../../services/app_settings_service.dart';
import '../../services/update_service.dart';
import '../../theme/app_theme.dart';
import 'analysis_bench_screen.dart';

/// デバッグを出せるか。
///
/// Android は自前で配っていて、テスト版の経路もある。iOS は App Store の
/// 公開版しか入れられず、審査では隠れた機能を置けない(ガイドライン 2.3.1)
/// ので、開発ビルドでだけ出す
bool get debugModeAvailable => kDebugMode || _isAndroid;

/// テスト版の経路があるのは自前配布の Android だけ。
/// (テストで差し替えられるよう、Platform ではなく defaultTargetPlatform を見る)
bool get _isAndroid => defaultTargetPlatform == TargetPlatform.android;

/// デバッグの画面。設定のいちばん下のバージョンを5回続けてタップすると、
/// その横に入口が出る。中身は配る側が自分の端末で確かめるためのもの
class DebugSettingsScreen extends ConsumerStatefulWidget {
  const DebugSettingsScreen({super.key});

  @override
  ConsumerState<DebugSettingsScreen> createState() =>
      _DebugSettingsScreenState();
}

class _DebugSettingsScreenState extends ConsumerState<DebugSettingsScreen> {
  bool _includeBeta = AppSettings.includeBetaUpdates;

  /// テスト版も受け取るかを切り替え、すぐ問い合わせ直す
  /// (オフにしたら、出ていたテスト版の知らせを消す)
  Future<void> _setIncludeBeta(bool enabled) async {
    await AppSettings.setIncludeBetaUpdates(enabled);
    if (!mounted) return;
    setState(() => _includeBeta = enabled);
    await ref.read(appUpdateProvider.notifier).checkNow();
  }

  /// 試作の機能を切り替え、置き場所(マップなど)にすぐ映す
  Future<void> _setFunFeature(FunFeature feature, bool enabled) async {
    await AppSettings.setFunFeature(feature, enabled);
    if (!mounted) return;
    ref.read(funFeaturesProvider.notifier).state = AppSettings.funFeatures;
    // どこに出るのかを伝える。オンにしたあと迷わせないため
    if (enabled) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(feature.hint)),
      );
    }
  }

  Future<void> _hide() async {
    final hadBeta = AppSettings.includeBetaUpdates;
    await AppSettings.setDebugMode(false);
    // 隠すと試作の機能も切れる。マップの再生ボタンなども消す
    ref.read(funFeaturesProvider.notifier).state = AppSettings.funFeatures;
    if (hadBeta) {
      // 隠すとテスト版の受け取りも切れる。知らせもそれに合わせる。
      // 問い合わせは画面を閉じてからでよいので待たない
      ref.read(appUpdateProvider.notifier).checkNow();
    }
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = KokoTokens.of(context);
    final update = ref.watch(appUpdateProvider);
    final funEnabled = ref.watch(funFeaturesProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('デバッグ')),
      body: ListView(
        padding: EdgeInsets.fromLTRB(16, 4, 16, 24 + context.systemBottomInset),
        children: [
          if (_isAndroid) ...[
            _SectionLabel('更新'),
            Card(
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  SwitchListTile(
                    secondary: const Icon(Icons.science_outlined),
                    title: const Text('テスト版も受け取る'),
                    subtitle: const Text(
                      '全員に配る前の版(配信スクリプトの --beta)も、更新として知らせる',
                    ),
                    value: _includeBeta,
                    onChanged: _setIncludeBeta,
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.system_update_alt),
                    title: Text(_updateStatus(update)),
                    subtitle: const Text('タップで問い合わせ直す'),
                    onTap: update.isLoading
                        ? null
                        : () => ref.read(appUpdateProvider.notifier).checkNow(),
                  ),
                ],
              ),
            ),
          ],
          _SectionLabel('AI'),
          Card(
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              leading: const Icon(Icons.speed_outlined),
              title: const Text('解析ベンチ'),
              subtitle: const Text('プロンプトの違いで結果がどう変わるかを、手元の記録で測る'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const AnalysisBenchScreen()),
              ),
            ),
          ),
          _SectionLabel('試作の機能'),
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (final feature in FunFeature.values) ...[
                  if (feature != FunFeature.values.first)
                    const Divider(height: 1),
                  SwitchListTile(
                    secondary: const Icon(Icons.auto_awesome_motion_outlined),
                    title: Text(feature.label),
                    subtitle: Text(feature.description),
                    value: funEnabled.contains(feature),
                    onChanged: (on) => _setFunFeature(feature, on),
                  ),
                ],
              ],
            ),
          ),
          _SectionLabel(''),
          Card(
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              leading: Icon(
                Icons.visibility_off_outlined,
                color: tokens.textMuted,
              ),
              title: const Text('デバッグを隠す'),
              subtitle: const Text(
                'テスト版の受け取りと試作の機能も切ります。バージョンを5回タップするとまた出ます',
              ),
              onTap: _hide,
            ),
          ),
        ],
      ),
    );
  }
}

/// 更新の確認の結果を1行で
String _updateStatus(AsyncValue<AppUpdate?> update) {
  if (update.isLoading) return '確認中…';
  if (update.hasError) return '確認できませんでした';
  final found = update.valueOrNull;
  return found == null ? 'お使いのバージョンが最新です' : '${found.label} が出ています';
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
      child: Text(text, style: KokoTokens.of(context).sectionLabel),
    );
  }
}
