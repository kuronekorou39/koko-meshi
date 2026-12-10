import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koko_meshi/models/meal_photo.dart';
import 'package:koko_meshi/screens/detail/photo_viewer_screen.dart';

void main() {
  testWidgets('タップで枠を出し入れしても写真の位置が動かない', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);

    final now = DateTime(2026, 12, 9);
    await tester.pumpWidget(
      MaterialApp(
        home: PhotoViewerScreen(
          photos: [
            // 原本の無い写真。読めない印が写真の代わりに真ん中に出る
            MealPhoto(
              id: 'p1',
              mealLogId: 'log1',
              localPath: 'missing.jpg',
              aiMenuName: '鮭の塩焼き',
              shotAt: now,
              createdAt: now,
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();

    final photo = find.text('写真を読み込めません');
    final before = tester.getCenter(photo);
    expect(find.text('鮭の塩焼き'), findsOneWidget);

    await tester.tap(photo);
    await tester.pumpAndSettle();
    expect(tester.getCenter(photo), before);

    await tester.tap(photo);
    await tester.pumpAndSettle();
    expect(tester.getCenter(photo), before);
    expect(find.byTooltip('カメラロールに保存'), findsOneWidget);
  });
}
