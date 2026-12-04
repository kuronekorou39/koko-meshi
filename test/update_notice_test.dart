import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koko_meshi/screens/home/timeline/update_banner.dart';
import 'package:koko_meshi/screens/settings/settings_footer.dart';
import 'package:koko_meshi/services/app_settings_service.dart';
import 'package:koko_meshi/services/update_service.dart';
import 'package:koko_meshi/theme/app_theme.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 新しいバージョンの知らせ。一覧の上の帯と設定の足元が、同じ確認の結果を見る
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

  /// 前回の確認で [latest] が出ていたことにする(間隔の内なので通信しない)
  Future<void> seed({String? latest}) async {
    SharedPreferences.setMockInitialValues({
      'update_last_checked': DateTime.now().millisecondsSinceEpoch,
      if (latest != null) ...{
        'update_latest_version': latest,
        'update_latest_url': 'https://example.com/kokomeshi-v$latest.apk',
      },
    });
    await AppSettings.init();
  }

  Future<void> pumpBoth(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.light(null),
          home: const Scaffold(
            body: Column(
              children: [UpdateBanner(), Spacer(), SettingsFooter()],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('帯を閉じると一覧には出さなくなるが、設定の足元には出し続ける', (tester) async {
    await seed(latest: '1.2.0');
    await pumpBoth(tester);

    expect(find.text('新しいバージョン v1.2.0 があります'), findsOneWidget);
    expect(find.text('v1.2.0 が出ています'), findsOneWidget);

    await tester.tap(find.byTooltip('閉じる'));
    await tester.pumpAndSettle();

    expect(find.text('新しいバージョン v1.2.0 があります'), findsNothing);
    expect(find.text('v1.2.0 が出ています'), findsOneWidget);
    // 次に起動したときも、この版の帯は出さない
    expect((await UpdateService.cached())?.dismissed, isTrue);
  });

  testWidgets('出ていなければ帯は無く、設定から確かめると最新だと伝える', (tester) async {
    await seed();
    await pumpBoth(tester);

    expect(find.textContaining('新しいバージョン'), findsNothing);
    expect(find.text('更新を確認'), findsOneWidget);

    // テストでは通信が 400 で返るので、前回の結果(出ていない)のまま
    await tester.tap(find.text('更新を確認'));
    await tester.pumpAndSettle();

    expect(find.text('お使いのバージョンが最新です'), findsOneWidget);
    expect(find.text('更新を確認'), findsOneWidget);
  });
}
