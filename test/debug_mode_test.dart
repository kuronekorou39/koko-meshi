import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koko_meshi/providers/app_settings_providers.dart';
import 'package:koko_meshi/screens/settings/settings_footer.dart';
import 'package:koko_meshi/services/app_settings_service.dart';
import 'package:koko_meshi/theme/app_theme.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// デバッグ(テスト版の受け取りなど)。設定のいちばん下のバージョンを
/// 5回続けてタップすると入口が出る(u2b-loop・OmniVerse と同じ)
void main() {
  setUpAll(() {
    PackageInfo.setMockInitialValues(
      appName: 'ココメシ',
      packageName: 'test',
      version: '1.0.0',
      buildNumber: '1',
      buildSignature: '',
    );
  });

  setUp(() async {
    // 前回の確認から間がないことにして、開いただけでは通信させない
    SharedPreferences.setMockInitialValues({
      'update_last_checked': DateTime.now().millisecondsSinceEpoch,
    });
    await AppSettings.init();
  });

  Future<void> pumpFooter(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.light(null),
          home: const Scaffold(body: Center(child: SettingsFooter())),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tapVersion(WidgetTester tester, int times) async {
    for (var i = 0; i < times; i++) {
      await tester.tap(find.text('ココメシ v1.0.0'));
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('バージョンを5回続けてタップするとデバッグの入口が出る', (tester) async {
    await pumpFooter(tester);
    expect(find.text('デバッグ'), findsNothing);

    // 間が空くと数え直す
    await tapVersion(tester, 4);
    await tester.pump(const Duration(seconds: 1));
    await tapVersion(tester, 1);
    expect(find.text('デバッグ'), findsNothing);

    await tapVersion(tester, 5);
    await tester.pumpAndSettle();
    expect(find.text('デバッグ'), findsOneWidget);
    expect(find.text('デバッグを出しました'), findsOneWidget);
    expect(AppSettings.debugMode, isTrue);
  });

  testWidgets('デバッグからテスト版を受け取るようにし、隠すと一緒に切れる', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      await AppSettings.setDebugMode(true);
      await pumpFooter(tester);

      await tester.tap(find.text('デバッグ'));
      await tester.pumpAndSettle();
      expect(find.text('テスト版も受け取る'), findsOneWidget);
      expect(find.text('解析ベンチ'), findsOneWidget);

      await tester.tap(find.text('テスト版も受け取る'));
      await tester.pumpAndSettle();
      expect(AppSettings.includeBetaUpdates, isTrue);
      // 切り替えたらすぐ問い合わせる(テストでは通信が 400 で返る)
      expect(find.text('確認できませんでした'), findsOneWidget);

      // 足元にも、テスト版を受け取っていることを出す
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('ココメシ v1.0.0（テスト版も受け取る）'), findsOneWidget);

      await tester.tap(find.text('デバッグ'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('デバッグを隠す'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('デバッグを隠す'));
      await tester.pumpAndSettle();

      expect(AppSettings.debugMode, isFalse);
      expect(AppSettings.includeBetaUpdates, isFalse);
      expect(find.text('デバッグ'), findsNothing);
      expect(find.text('ココメシ v1.0.0'), findsOneWidget);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('テスト版の経路が無い iOS では、受け取りの切替を出さない', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      await AppSettings.setDebugMode(true);
      await pumpFooter(tester);

      await tester.tap(find.text('デバッグ'));
      await tester.pumpAndSettle();
      expect(find.text('テスト版も受け取る'), findsNothing);
      expect(find.text('解析ベンチ'), findsOneWidget);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('軌跡の再生はデバッグの中で切り替え、隠すと一緒に切れる', (tester) async {
    await AppSettings.setDebugMode(true);
    late WidgetRef ref;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.light(null),
          home: Scaffold(
            body: Center(
              child: Consumer(
                builder: (context, r, _) {
                  ref = r;
                  return const SettingsFooter();
                },
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('デバッグ'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('軌跡の再生'));
    await tester.pumpAndSettle();
    expect(AppSettings.funFeatures, {FunFeature.trace});
    // マップの再生ボタンはこれを見ている
    expect(ref.read(funFeaturesProvider), {FunFeature.trace});

    await tester.ensureVisible(find.text('デバッグを隠す'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('デバッグを隠す'));
    await tester.pumpAndSettle();
    expect(AppSettings.funFeatures, isEmpty);
    expect(ref.read(funFeaturesProvider), isEmpty);
  });
}
