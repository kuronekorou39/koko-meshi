import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:koko_meshi/models/meal_log.dart';
import 'package:koko_meshi/models/meal_photo.dart';
import 'package:koko_meshi/models/meal_type.dart';
import 'package:koko_meshi/providers/meal_providers.dart';
import 'package:koko_meshi/screens/detail/meal_detail_screen.dart';
import 'package:koko_meshi/services/app_settings_service.dart';
import 'package:koko_meshi/theme/app_theme.dart';
import 'package:koko_meshi/widgets/cached_photo_image.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 詳細画面が、写真・場所・AIの結果を並べて描けること(部品を分けたときの
/// 通し確認)。DBは用意せず、記録と写真は provider を差し替えて渡す
void main() {
  setUpAll(() async {
    await initializeDateFormatting('ja');
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init();
  });

  final at = DateTime(2026, 7, 1, 12, 30);
  final log = MealLog(
    id: 'l1',
    mealType: MealType.homeCooking,
    eatenAt: at,
    createdAt: at,
    locationTag: 'home',
  );
  final photos = <MealPhoto>[
    // 名前を絞りきれなかった解析の結果
    MealPhoto(
      id: 'p1',
      mealLogId: 'l1',
      localPath: 'missing/p1.jpg',
      shotAt: at,
      createdAt: at,
      aiStatus: 'completed',
      aiMenuName: 'カレーライス',
      aiEstimatedPrice: 1200,
      aiEstimatedCalories: 850,
      aiConfidence: 'low',
      aiCandidates: '["カレーライス","ハヤシライス"]',
    ),
    MealPhoto(
      id: 'p2',
      mealLogId: 'l1',
      localPath: 'missing/p2.jpg',
      shotAt: at,
      createdAt: at,
      aiStatus: 'failed',
      aiError: '料理が写っていませんでした',
    ),
  ];

  testWidgets('写真・場所・AIの結果を並べ、サムネイルで写真を切り替えられる', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 1000);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          mealLogProvider('l1').overrideWith((ref) async => log),
          mealPhotosProvider('l1').overrideWith((ref) async => photos),
        ],
        child: MaterialApp(
          theme: AppTheme.light(null),
          home: const MealDetailScreen(mealLogId: 'l1'),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    // 写真: 大きい1枚と、2枚ぶんのサムネイル
    expect(find.text('1 / 2'), findsOneWidget);
    expect(find.byType(CachedPhotoImage), findsNWidgets(3));
    // 種別と場所
    expect(find.text('自炊'), findsOneWidget);
    expect(find.text('自宅'), findsOneWidget);
    // AIの結果: 名前(と候補のチップ)・価格・カロリー
    expect(find.text('カレーライス'), findsNWidgets(2));
    expect(find.text('ハヤシライス'), findsOneWidget);
    expect(find.text('AIが決めきれませんでした。近いものを選べます'), findsOneWidget);
    expect(find.text('¥1,200'), findsOneWidget);
    expect(find.text('850 kcal'), findsOneWidget);
    expect(find.text('AIで再解析'), findsOneWidget);

    // 2枚目のサムネイルを押すと、その写真の結果に替わる
    await tester.tap(find.byType(CachedPhotoImage).at(2));
    await tester.pump();

    expect(find.text('2 / 2'), findsOneWidget);
    expect(find.text('解析に失敗しました'), findsOneWidget);
    expect(find.text('料理が写っていませんでした'), findsOneWidget);
    expect(find.text('再解析'), findsOneWidget);
    expect(find.text('カレーライス'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
