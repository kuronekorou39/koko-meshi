import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koko_meshi/screens/home/map/map_filter.dart';
import 'package:koko_meshi/screens/home/map/map_filter_sheet.dart';
import 'package:koko_meshi/theme/app_theme.dart';

void main() {
  testWidgets('「カスタム」で日付の選択が日本語で開く', (tester) async {
    late BuildContext ctx;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(null),
        // アプリ本体(app.dart)と同じ言語の設定
        locale: const Locale('ja'),
        supportedLocales: const [Locale('ja')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Builder(
          builder: (c) {
            ctx = c;
            return const Scaffold();
          },
        ),
      ),
    );
    showMapFilterSheet(ctx, const MapFilter());
    await tester.pumpAndSettle();

    await tester.tap(find.text('カスタム'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('保存'), findsOneWidget);
  });
}
