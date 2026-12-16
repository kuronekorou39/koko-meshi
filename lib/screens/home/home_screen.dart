import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../../database/local_database.dart';
import '../../models/meal_log.dart';
import '../../models/meal_photo.dart';
import '../../models/meal_type.dart';
import '../../providers/map_focus_providers.dart';
import '../../providers/meal_providers.dart';
import '../../services/ai_analysis_service.dart';
import '../../services/app_settings_service.dart';
import 'package:geolocator/geolocator.dart';
import '../../services/photo_service.dart';
import '../../widgets/coach_mark.dart';
import '../capture/camera_screen.dart';
import 'home_rail.dart';
import 'timeline/timeline_tab.dart';
import 'map/map_tab.dart';
import 'welcome_dialog.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  static const _uuid = Uuid();
  int _currentIndex = 0;

  /// 撮影ボタン。初回の案内で囲む相手
  final _cameraKey = GlobalKey();

  /// マップを一度でも開いたか。開くまでは地図を作らない(起動を重くしない)。
  /// 開いたあとは裏に回しても残すので、戻るたびに読み込み直さずに済む
  bool _mapOpened = false;

  @override
  void initState() {
    super.initState();
    // アプリ起動時、未解析(pending)のまま残っている写真があれば解析を回す
    // (モデルDL前に保存した写真などが「解析中」のまま止まらないように)
    _runBackgroundAi();
    WidgetsBinding.instance.addPostFrameCallback((_) => _showFirstRunGuide());
  }

  /// 記録が1件も無い人に一度だけ、あいさつ([showWelcomeDialog])を出してから
  /// どこから撮るのかを教える
  Future<void> _showFirstRunGuide() async {
    const tips = [CoachTip.welcome, CoachTip.camera];
    if (tips.every(AppSettings.isCoachTipSeen)) return;
    final List<MealLog> mealLogs;
    try {
      mealLogs = await ref.read(mealLogsProvider.future);
    } catch (_) {
      return;
    }
    if (!mounted) return;
    // すでに記録がある人(更新や復元で入ってきた人)には要らない
    if (mealLogs.isNotEmpty) {
      for (final tip in tips) {
        await AppSettings.markCoachTipSeen(tip);
      }
      return;
    }

    var delay = _firstTipDelay;
    if (!AppSettings.isCoachTipSeen(CoachTip.welcome)) {
      // 一覧が出たのを見せてから重ねる
      await Future<void>.delayed(_welcomeDelay);
      if (!mounted) return;
      await showWelcomeDialog(context);
      await AppSettings.markCoachTipSeen(CoachTip.welcome);
      if (!mounted) return;
      // あいさつを読んだあとなので、画面を見直す間は短くてよい
      delay = _tipAfterWelcomeDelay;
    }
    if (AppSettings.isCoachTipSeen(CoachTip.camera)) return;
    final shown = await showCoachMark(
      context,
      targetKey: _cameraKey,
      delay: delay,
      // 位置情報の扱いはあいさつではなくここで伝える(撮るときに使うので)
      message: 'ここから撮影！\n撮った場所も一緒に記録します\n位置情報がオフでも使えます',
    );
    if (shown) await AppSettings.markCoachTipSeen(CoachTip.camera);
  }

  /// 起動してから、あいさつを出すまで
  static const _welcomeDelay = Duration(milliseconds: 600);

  /// 起動してから撮影ボタンの案内を出すまで(あいさつを出さないとき)
  static const _firstTipDelay = Duration(seconds: 2);

  /// あいさつを閉じてから撮影ボタンの案内を出すまで
  static const _tipAfterWelcomeDelay = Duration(seconds: 1);

  @override
  Widget build(BuildContext context) {
    // 詳細画面などから場所を指定されたらマップへ切り替える。
    // 寄る操作自体はマップ側が行う
    ref.listen(mapFocusProvider, (_, next) {
      if (next != null && _currentIndex != 1) _selectTab(1);
    });

    // 横向きは縦が足りないので、下のタブをやめて左の1列にまとめる
    final wide = MediaQuery.orientationOf(context) == Orientation.landscape;
    HomeNav? navFor(int tab) => !wide
        ? null
        : HomeNav(
            tabIndex: _currentIndex,
            onSelectTab: _selectTab,
            onCamera: _onCameraPressed,
            cameraKey: _currentIndex == tab ? _cameraKey : null,
          );

    return Scaffold(
      // キーボードで地図や一覧を伸び縮みさせない(各画面の入力欄が自分で避ける)
      resizeToAvoidBottomInset: false,
      body: IndexedStack(
        index: _currentIndex,
        children: [
          TimelineTab(
            onLibraryPressed: _onLibraryPressed,
            nav: navFor(0),
            isActive: _currentIndex == 0,
          ),
          if (_mapOpened)
            MapTab(nav: navFor(1), isActive: _currentIndex == 1)
          else
            const SizedBox.shrink(),
        ],
      ),
      // 撮影ボタンだけはタブより大きくし、下のバーから上へはみ出させる。
      // バーの真ん中の項目は、その下に「撮影」の名前を出すための場所
      floatingActionButton: wide
          ? null
          : _CameraButton(key: _cameraKey, onPressed: _onCameraPressed),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
      bottomNavigationBar: wide
          ? null
          : NavigationBar(
              selectedIndex: _currentIndex == 0 ? 0 : 2,
              onDestinationSelected: _onDestinationSelected,
              destinations: [
                const NavigationDestination(
                  icon: Icon(Icons.receipt_long_outlined),
                  selectedIcon: Icon(Icons.receipt_long),
                  label: '記録',
                ),
                const NavigationDestination(
                  icon: SizedBox.square(dimension: 24),
                  label: '撮影',
                ),
                const NavigationDestination(
                  icon: Icon(Icons.map_outlined),
                  selectedIcon: Icon(Icons.map),
                  label: 'マップ',
                ),
              ],
            ),
    );
  }

  /// NavigationBar のタップ処理
  /// 真ん中（index=1）はカメラ起動、タブ切り替えしない
  void _onDestinationSelected(int index) {
    if (index == 1) {
      _onCameraPressed();
      return;
    }
    _selectTab(index == 0 ? 0 : 1);
  }

  void _selectTab(int tab) {
    setState(() {
      _currentIndex = tab;
      if (tab == 1) _mapOpened = true;
    });
  }

  /// カメラ直接起動 → カメラ画面内で確認 → 保存
  Future<void> _onCameraPressed() async {
    final result = await Navigator.push<CameraCaptureResult>(
      context,
      MaterialPageRoute(builder: (_) => const CameraScreen()),
    );
    if (result == null || !mounted) return;

    await _quickSavePhoto(
      result.photo,
      aiEnabled: result.aiEnabled,
      position: result.position,
      address: result.address,
      locationTag: result.locationTag,
    );
  }

  /// ライブラリから選択 → CaptureScreen へ
  Future<void> _onLibraryPressed() async {
    final photos = await PhotoService.pickPhotos();
    if (photos.isEmpty || !mounted) return;
    await _handleLibraryPhotos(photos);
  }

  /// カメラ撮影 → 即保存（マージ判定あり）
  ///
  /// 写真はもう撮り終えているので、ここには捨てる道を作らない。直前の記録に
  /// 足すかを答えずにダイアログを閉じたら(戻る操作など)、新しい記録にする
  Future<void> _quickSavePhoto(
    XFile xfile, {
    bool aiEnabled = true,
    Position? position,
    String? address,
    String? locationTag,
  }) async {
    final recentMeal = _recentMealToMergeInto();
    if (recentMeal != null) {
      final choice = await _showMergeDialog(recentMeal, cancelable: false);
      if (!mounted) return;
      if (choice == _MergeChoice.merge) {
        await _mergePhotos(
          recentMeal.id,
          [xfile],
          aiEnabled: aiEnabled,
          position: position,
        );
        return;
      }
    }

    // 新規記録として即保存（GPS・場所はカメラ画面から受け取り済み）
    final mealLogId = _uuid.v4();
    final double? lat = position?.latitude;
    final double? lng = position?.longitude;

    final created = <String>[];
    try {
      // ファイルを先に置いてから、記録と写真の行をまとめて書く。記録を
      // 先に作ると、コピーに失敗したときに写真の無い記録が残る
      final localPath = await PhotoService.saveToLocalFromPath(xfile.path);
      created.add(localPath);
      final thumbnailPath = await PhotoService.generateThumbnail(localPath);
      created.addAll([?thumbnailPath]);

      await LocalDatabase.insertMealWithPhotos(
        MealLog(
          id: mealLogId,
          mealType: MealType.unset,
          eatenAt: DateTime.now(),
          latitude: lat,
          longitude: lng,
          locationTag: locationTag,
          createdAt: DateTime.now(),
        ),
        [
          MealPhoto(
            id: _uuid.v4(),
            mealLogId: mealLogId,
            localPath: localPath,
            originalLocalPath: localPath,
            thumbnailUrl: thumbnailPath,
            skipAi: !aiEnabled,
            aiStatus: aiEnabled ? 'pending' : 'skipped',
            shotAt: DateTime.now(),
            latitude: lat,
            longitude: lng,
            createdAt: DateTime.now(),
          ),
        ],
      );
    } catch (e) {
      await PhotoService.deleteFiles(created);
      _showSaveError(e);
      return;
    }
    // 写真の置き場所へ写したので、カメラが撮った一時ファイルは要らない
    unawaited(PhotoService.deleteTemporary([xfile.path]));

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('写真を保存しました'),
          duration: Duration(seconds: 1),
        ),
      );
    }

    // バックグラウンドAI解析
    _runBackgroundAi();
  }

  /// ライブラリ写真 → マージ判定 → CaptureScreen
  Future<void> _handleLibraryPhotos(List<XFile> photos) async {
    final recentMeal = _recentMealToMergeInto();
    if (recentMeal != null) {
      // こちらは選び直せるので、やめる道も残す
      final choice = await _showMergeDialog(recentMeal, cancelable: true);
      if (!mounted || choice == null) return;
      if (choice == _MergeChoice.merge) {
        await _mergePhotos(recentMeal.id, photos);
        return;
      }
    }

    if (mounted) {
      context.push('/capture', extra: photos);
    }
  }

  /// 写真を足すか尋ねる相手。いちばん新しい記録が、食べてから
  /// [_mergeWindow] 以内のときだけ
  MealLog? _recentMealToMergeInto() {
    final mealLogs = ref.read(mealLogsProvider).valueOrNull ?? const [];
    final recent = mealLogs.firstOrNull;
    if (recent == null) return null;
    final elapsed = DateTime.now().difference(recent.eatenAt);
    return elapsed <= _mergeWindow ? recent : null;
  }

  /// 直前の記録に足すか尋ねる間合い
  static const _mergeWindow = Duration(minutes: 30);

  /// マージダイアログ。
  ///
  /// [cancelable] が false のときは「キャンセル」を出さず、枠の外を押しても
  /// 閉じない。戻る操作で閉じたときは null が返るので、呼び出し側で
  /// 新しい記録として扱う
  Future<_MergeChoice?> _showMergeDialog(
    MealLog mealLog, {
    required bool cancelable,
  }) async {
    final timeStr = DateFormat('HH:mm', 'ja').format(mealLog.eatenAt);
    return showDialog<_MergeChoice>(
      context: context,
      barrierDismissible: cancelable,
      builder: (context) => AlertDialog(
        title: const Text('直前の記録に追加'),
        content: Text('$timeStr の${mealLog.mealType.label}に写真を追加しますか？'),
        actions: [
          if (cancelable)
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('キャンセル'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(context, _MergeChoice.separate),
            child: const Text('新しく記録'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, _MergeChoice.merge),
            child: const Text('追加する'),
          ),
        ],
      ),
    );
  }

  /// 既存の食事記録に写真を追加。
  ///
  /// [aiEnabled] と [position] はカメラ画面で決めたもの。新しい記録にする
  /// ときと同じ扱いにする(AIを切って撮った写真を、足す先が既存の記録だから
  /// といって解析しない)
  Future<void> _mergePhotos(
    String mealLogId,
    List<XFile> xfiles, {
    bool aiEnabled = true,
    Position? position,
  }) async {
    var added = 0;
    final created = <String>[];
    try {
      for (final xfile in xfiles) {
        created.clear();
        final localPath = await PhotoService.saveToLocalFromPath(xfile.path);
        created.add(localPath);
        final thumbnailPath = await PhotoService.generateThumbnail(localPath);
        created.addAll([?thumbnailPath]);

        // カメラの写真の EXIF には位置が入らないので、撮影画面で取った位置を使う
        final exif = await PhotoService.readExifData(xfile.path);
        final lat = exif.hasLocation ? exif.latitude : position?.latitude;
        final lng = exif.hasLocation ? exif.longitude : position?.longitude;

        await LocalDatabase.insertMealPhoto(
          MealPhoto(
            id: _uuid.v4(),
            mealLogId: mealLogId,
            localPath: localPath,
            originalLocalPath: localPath,
            thumbnailUrl: thumbnailPath,
            skipAi: !aiEnabled,
            aiStatus: aiEnabled ? 'pending' : 'skipped',
            shotAt: exif.dateTime ?? DateTime.now(),
            latitude: lat,
            longitude: lng,
            createdAt: DateTime.now(),
          ),
        );
        added++;
      }
    } catch (e) {
      // 行を書けなかった写真のために置いたファイルは消す
      await PhotoService.deleteFiles(created);
      _showSaveError(e);
    }
    if (added == 0) return;
    // 写したものの一時ファイル(カメラの撮影・ライブラリの写し)は要らない
    unawaited(
      PhotoService.deleteTemporary(xfiles.take(added).map((x) => x.path)),
    );

    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('$added枚の写真を追加しました')));
    }

    _runBackgroundAi();
  }

  void _showSaveError(Object error) {
    debugPrint('[Home] save failed: $error');
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('写真を保存できませんでした: $error')));
  }

  /// バックグラウンドAI解析。結果は書き込みの知らせで一覧に届く。
  /// 起動時(initState)にも呼ばれるため例外は握って落とさない
  /// (テスト環境のDB未初期化や、起動直後のI/O失敗でクラッシュさせない)
  Future<void> _runBackgroundAi() async {
    try {
      await AiAnalysisService.processPendingPhotos();
    } catch (e) {
      debugPrint('[Home] background AI failed: $e');
    }
  }
}

/// 「直前の記録に追加」ダイアログの答え
enum _MergeChoice {
  /// 直前の記録に足す
  merge,

  /// 新しい記録にする
  separate,
}

/// 下のバーの真ん中に載せる撮影ボタン。漆色の大きな丸で、バーと同じ色の
/// 縁を付けて、上の一覧や地図から切り離して見せる
class _CameraButton extends StatelessWidget {
  const _CameraButton({super.key, required this.onPressed});

  final VoidCallback onPressed;

  static const double _size = 64;
  static const double _ring = 4;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final barColor =
        NavigationBarTheme.of(context).backgroundColor ?? scheme.surface;
    return Container(
      padding: const EdgeInsets.all(_ring),
      decoration: BoxDecoration(color: barColor, shape: BoxShape.circle),
      child: SizedBox.square(
        dimension: _size,
        child: FloatingActionButton(
          heroTag: null,
          tooltip: '撮影',
          elevation: 0,
          highlightElevation: 0,
          backgroundColor: scheme.primary,
          foregroundColor: scheme.onPrimary,
          shape: const CircleBorder(),
          onPressed: onPressed,
          child: const Icon(Icons.photo_camera, size: 30),
        ),
      ),
    );
  }
}
