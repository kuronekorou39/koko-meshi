import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import 'providers/app_settings_providers.dart';
import 'screens/home/home_screen.dart';
import 'screens/capture/capture_screen.dart';
import 'screens/detail/meal_detail_screen.dart';
import 'screens/settings/settings_screen.dart';
import 'theme/app_theme.dart';
import 'widgets/side_gutter.dart';

final navigatorKey = GlobalKey<NavigatorState>();

final _router = GoRouter(
  navigatorKey: navigatorKey,
  initialLocation: '/',
  routes: [
    GoRoute(
      path: '/',
      builder: (context, state) => const HomeScreen(),
    ),
    GoRoute(
      path: '/capture',
      // ライブラリから選んだ写真を受け取る(カメラで撮った写真は
      // この画面を通らず、カメラ画面からそのまま記録する)
      builder: (context, state) =>
          CaptureScreen(initialPhotos: state.extra as List<XFile>?),
    ),
    GoRoute(
      path: '/meal/:id',
      builder: (context, state) => MealDetailScreen(
        mealLogId: state.pathParameters['id']!,
      ),
    ),
    GoRoute(
      path: '/settings',
      builder: (context, state) => const SettingsScreen(),
    ),
  ],
);

class KokoMeshiApp extends ConsumerWidget {
  const KokoMeshiApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fontFamily = ref.watch(appFontProvider).family;
    return MaterialApp.router(
      title: 'ココメシ',
      theme: AppTheme.light(fontFamily),
      darkTheme: AppTheme.dark(fontFamily),
      routerConfig: _router,
      // 日付の選択や文字のコピーなど、Flutter が出す部品の文言も日本語にする
      // (これが無いと英語のままで、日本語を指定した日付の選択は開けずに落ちる)
      locale: const Locale('ja'),
      supportedLocales: const [Locale('ja')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      // 横向きの左右の余白はアプリの外枠でまとめて取る
      builder: (context, child) => SideGutter(child: child!),
      debugShowCheckedModeBanner: false,
    );
  }
}
