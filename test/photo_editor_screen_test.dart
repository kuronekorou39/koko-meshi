import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:koko_meshi/screens/editor/photo_edit_core.dart';
import 'package:koko_meshi/screens/editor/photo_editor_screen.dart';
import 'package:koko_meshi/theme/app_theme.dart';
import 'package:path/path.dart' as p;

/// エディタの画面が、3つのタブとも描けること(部品を分けたときの通し確認)
void main() {
  late Directory dir;
  late String photoPath;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('editor');
    photoPath = p.join(dir.path, 'photo.jpg');
    final image = img.Image(width: 64, height: 48);
    img.fill(image, color: img.ColorRgb8(200, 120, 40));
    File(photoPath).writeAsBytesSync(img.encodeJpg(image));
  });
  tearDown(() => dir.deleteSync(recursive: true));

  testWidgets('切り抜き・フィルター・調整のタブを行き来できる', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 800);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(null),
        home: PhotoEditorScreen(imagePath: photoPath),
      ),
    );

    // 画像の読み込みは本物の入出力とデコードなので、テストの時計の外で待つ
    await tester.runAsync(() async {
      for (var i = 0; i < 100; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await tester.pump();
        if (find.byTooltip('90度回転').evaluate().isNotEmpty) break;
      }
    });
    await tester.pumpAndSettle();

    // 切り抜き: ルーラーと縦横比
    expect(find.byTooltip('90度回転'), findsOneWidget);
    expect(find.text('0.0°'), findsOneWidget);
    expect(find.text('1:1'), findsOneWidget);

    await tester.tap(find.text('フィルター'));
    await tester.pumpAndSettle();
    for (final preset in kFilterPresets) {
      expect(find.text(preset.preset), findsOneWidget);
    }

    await tester.tap(find.text('調整'));
    await tester.pumpAndSettle();
    expect(find.text('明るさ'), findsOneWidget);
    expect(find.text('ビネット'), findsOneWidget);
    expect(find.byType(Slider), findsNWidgets(5));

    await tester.tap(find.text('切り抜き'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('90度回転'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
