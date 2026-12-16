import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koko_meshi/models/saved_place.dart';
import 'package:koko_meshi/providers/meal_providers.dart';
import 'package:koko_meshi/screens/settings/settings_screen.dart';
import 'package:koko_meshi/screens/settings/settings_widgets.dart';
import 'package:koko_meshi/services/app_settings_service.dart';
import 'package:koko_meshi/theme/app_theme.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() async {
    // DBは用意しない。件数や場所が読めなくても升は並ぶので、配置だけを見る
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init();
    PackageInfo.setMockInitialValues(
      appName: 'ココメシ',
      packageName: 'test',
      version: '0.0.0',
      buildNumber: '1',
      buildSignature: '',
    );
  });

  Future<void> pumpSettings(
    WidgetTester tester,
    Size size, {
    List<SavedPlace>? places,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          if (places != null)
            savedPlacesProvider.overrideWith((ref) async => places),
        ],
        child: MaterialApp(
          theme: AppTheme.light(null),
          home: const SettingsScreen(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }

  // 縦向きの電話 / 横向きの電話 / 小さい電話 / タブレットの縦と横
  const sizes = {
    '縦向きの電話': Size(390, 800),
    '横向きの電話': Size(800, 360),
    '小さい電話の縦': Size(320, 520),
    '小さい電話の横': Size(520, 320),
    'タブレットの縦': Size(820, 1180),
    'タブレットの横': Size(1180, 820),
  };

  for (final entry in sizes.entries) {
    testWidgets('${entry.key}でも、送らずに全部の升が画面に収まる', (tester) async {
      await pumpSettings(tester, entry.value);

      // はみ出しがあればここで例外になっている
      expect(tester.takeException(), isNull);
      // 画面そのものは送れない
      expect(find.byType(Scrollable), findsNothing);

      // AI・記録・場所・詳細設定・位置情報。バックアップは詳細設定の中。
      // 試作の機能(軌跡の再生)はデバッグの中なので升は無い
      final tiles = find.byType(BentoTile);
      expect(tiles, findsNWidgets(5));
      expect(find.text('詳細設定'), findsOneWidget);
      expect(find.text('軌跡の再生'), findsNothing);
      final screen = Offset.zero & entry.value;
      for (final element in tiles.evaluate()) {
        final box = element.renderObject! as RenderBox;
        final rect = box.localToGlobal(Offset.zero) & box.size;
        expect(screen.contains(rect.topLeft), isTrue);
        expect(screen.contains(rect.bottomRight), isTrue);
      }
      expect(find.text('ココメシ v0.0.0'), findsOneWidget);
    });
  }

  testWidgets('詳細設定から、バックアップとプライバシーポリシーとライセンスへ行ける', (tester) async {
    await pumpSettings(tester, const Size(390, 800));

    await tester.tap(find.text('詳細設定'));
    await tester.pumpAndSettle();
    expect(find.text('バックアップを作成'), findsOneWidget);
    expect(find.text('バックアップから復元'), findsOneWidget);
    // ストアの審査で、アプリの中から辿れることを求められる
    expect(find.text('プライバシーポリシー'), findsOneWidget);

    await tester.tap(find.text('ライセンス'));
    await tester.pumpAndSettle();
    expect(find.byType(LicensePage), findsOneWidget);
  });
  testWidgets('保存場所の升は件数を出し、押すと一覧を開く', (tester) async {
    final at = DateTime(2026, 7, 1);
    await pumpSettings(
      tester,
      const Size(390, 800),
      places: [
        SavedPlace(
          id: 'home',
          name: '自宅',
          latitude: 35,
          longitude: 139,
          iconType: 'home',
          createdAt: at,
        ),
        SavedPlace(
          id: 'p1',
          name: '会社',
          latitude: 35.1,
          longitude: 139.1,
          iconType: 'favorite',
          createdAt: at,
        ),
      ],
    );

    expect(find.text('2 か所'), findsOneWidget);

    await tester.tap(find.text('保存場所'));
    await tester.pumpAndSettle();
    expect(find.text('自宅'), findsOneWidget);
    expect(find.text('会社'), findsOneWidget);
    expect(find.byTooltip('削除'), findsNWidgets(2));
  });
}
