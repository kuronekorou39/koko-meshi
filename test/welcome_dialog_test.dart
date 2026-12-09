import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koko_meshi/screens/home/welcome_dialog.dart';
import 'package:koko_meshi/theme/app_theme.dart';

void main() {
  Future<void> open(WidgetTester tester, Size size) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(null),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => showWelcomeDialog(context),
                child: const Text('開く'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('開く'));
    await tester.pumpAndSettle();
  }

  testWidgets('記録が外部に送られないことを伝え、はじめるで閉じる', (tester) async {
    await open(tester, const Size(390, 800));

    expect(find.text('ダウンロードありがとう'), findsOneWidget);
    expect(find.text('記録はこのスマホの中だけ'), findsOneWidget);

    // 外を押しても閉じない(読まずに消えないように)
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.text('ダウンロードありがとう'), findsOneWidget);

    await tester.tap(find.text('はじめる'));
    await tester.pumpAndSettle();
    expect(find.text('ダウンロードありがとう'), findsNothing);
  });

  testWidgets('動きを減らす設定なら開いた瞬間から全部出ている', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(null),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showWelcomeDialog(context),
              child: const Text('開く'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('開く'));
    await tester.pump();
    await tester.pump();

    final button = find.text('はじめる');
    final fade = tester.widget<FadeTransition>(
      find.ancestor(of: button, matching: find.byType(FadeTransition)).first,
    );
    expect(fade.opacity.value, 1);
  });

  testWidgets('小さい電話の横向きでもはみ出さずに閉じられる', (tester) async {
    await open(tester, const Size(520, 320));

    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(find.text('はじめる'), 100);
    await tester.tap(find.text('はじめる'));
    await tester.pumpAndSettle();
    expect(find.text('ダウンロードありがとう'), findsNothing);
  });
}
