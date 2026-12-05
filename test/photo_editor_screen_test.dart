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

  /// 画像の読み込みは本物の入出力とデコードなので、テストの時計の外で待つ
  Future<void> waitForImage(WidgetTester tester) async {
    await tester.runAsync(() async {
      for (var i = 0; i < 100; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await tester.pump();
        if (find.byTooltip('90度回転').evaluate().isNotEmpty) break;
      }
    });
    await tester.pumpAndSettle();
  }

  void useSmallScreen(WidgetTester tester) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 800);
    addTearDown(tester.view.reset);
  }

  testWidgets('切り抜き・フィルター・調整のタブを行き来できる', (tester) async {
    useSmallScreen(tester);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(null),
        home: PhotoEditorScreen(imagePath: photoPath),
      ),
    );
    await waitForImage(tester);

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

  testWidgets('90度回転の途中で完了を押しても、回し終えた向きで決まる', (tester) async {
    useSmallScreen(tester);
    PhotoEditOutcome? outcome;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(null),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              outcome = await Navigator.push<PhotoEditOutcome>(
                context,
                MaterialPageRoute(
                  builder: (_) => PhotoEditorScreen(imagePath: photoPath),
                ),
              );
            },
            child: const Text('開く'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('開く'));
    await tester.pump();
    await waitForImage(tester);

    await tester.tap(find.byTooltip('90度回転'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.byTooltip('完了'));
    await tester.pumpAndSettle();

    final applied = outcome as PhotoEditApplied;
    expect(applied.params.rotationDeg, 90);
  });

  testWidgets('調整のスライダーは整数に丸める(0に戻せば無編集に戻る)', (tester) async {
    useSmallScreen(tester);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(null),
        home: PhotoEditorScreen(imagePath: photoPath),
      ),
    );
    await waitForImage(tester);
    await tester.tap(find.text('調整'));
    await tester.pumpAndSettle();

    final brightness = find.byType(Slider).first;
    await tester.drag(brightness, const Offset(7.3, 0));
    await tester.pumpAndSettle();
    final value = tester.widget<Slider>(brightness).value;
    expect(value, isNot(0));
    expect(value, value.roundToDouble());
  });
}
