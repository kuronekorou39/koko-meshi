import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../database/local_database.dart';
import '../../models/meal_log.dart';
import '../../models/meal_photo.dart';
import '../../models/meal_type.dart';
import '../../providers/app_settings_providers.dart';
import '../../providers/meal_providers.dart';
import '../../services/ai_analysis_service.dart';
import '../../services/app_settings_service.dart';
import '../../services/gemma_download_manager.dart';
import '../../services/gemma_ondevice_service.dart';
import '../../services/photo_edit_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/meal_type_picker.dart';
import '../editor/photo_edit_core.dart';
import '../editor/photo_editor_screen.dart';
import 'meal_location_row.dart';
import 'meal_photo_gallery.dart';
import 'photo_ai_result_card.dart';
import 'photo_info_edit_sheet.dart';
import 'reanalyze_dialog.dart';

class MealDetailScreen extends ConsumerStatefulWidget {
  final String mealLogId;

  const MealDetailScreen({super.key, required this.mealLogId});

  @override
  ConsumerState<MealDetailScreen> createState() => _MealDetailScreenState();
}

class _MealDetailScreenState extends ConsumerState<MealDetailScreen> {
  int _selectedPhotoIndex = 0;

  /// 端末内AIモデル(E2B)がインストール済みか。null=未確認。
  /// GemmaDownloadManagerが画面をまたいで保持しているので、この画面を
  /// 開いたままDLが完了した場合も表示が追従する
  final ValueListenable<bool?> _e2bInstalled = GemmaDownloadManager.instance
      .installedOf(GemmaModelKind.e2b);

  @override
  void initState() {
    super.initState();
    _e2bInstalled.addListener(_onE2bInstalledChanged);
    // 端末内AIモード時のみ最新化を依頼する(結果は_e2bInstalledに反映される)
    if (ref.read(aiModeProvider) == AiAnalysisMode.onDevice) {
      GemmaDownloadManager.instance.refreshInstalled(GemmaModelKind.e2b);
    }
  }

  void _onE2bInstalledChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _e2bInstalled.removeListener(_onE2bInstalledChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 写真や記録が書き換わると(解析の結果・編集・確かめの結果も)、
    // provider が読み直して描き直される。こちらで見張る必要は無い
    final mealLogAsync = ref.watch(mealLogProvider(widget.mealLogId));
    final photosAsync = ref.watch(mealPhotosProvider(widget.mealLogId));

    photosAsync.whenData((photos) {
      // indexが範囲外にならないように
      if (_selectedPhotoIndex >= photos.length && photos.isNotEmpty) {
        _selectedPhotoIndex = photos.length - 1;
      }
    });

    final tokens = KokoTokens.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('食事の詳細'),
        actions: [
          IconButton(
            icon: const Icon(Icons.delete_outline),
            tooltip: '記録を削除',
            onPressed: () => _confirmDelete(context),
          ),
        ],
      ),
      body: mealLogAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(
          child: Text('エラー: $e', style: TextStyle(color: tokens.textMuted)),
        ),
        data: (mealLog) {
          if (mealLog == null) {
            return Center(
              child: Text(
                '記録が見つかりません',
                style: TextStyle(color: tokens.textMuted),
              ),
            );
          }

          final dateFormat = DateFormat('yyyy年M月d日 (E) HH:mm', 'ja');

          return SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              16,
              8,
              16,
              32 + context.systemBottomInset,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                photosAsync.when(
                  loading: () => const SizedBox(
                    height: 300,
                    child: Center(child: CircularProgressIndicator()),
                  ),
                  error: (e, _) => SizedBox(
                    height: 300,
                    child: Center(
                      child: Text(
                        '写真の読み込みに失敗: $e',
                        style: TextStyle(color: tokens.textMuted),
                      ),
                    ),
                  ),
                  data: (photos) => MealPhotoGallery(
                    photos: photos,
                    selectedIndex: _selectedPhotoIndex,
                    onSelect: (index) =>
                        setState(() => _selectedPhotoIndex = index),
                    onEdit: _editPhoto,
                  ),
                ),
                const SizedBox(height: 16),
                _buildMetaRow(mealLog, dateFormat),
                MealLocationRow(mealLog: mealLog),
                const SizedBox(height: 16),
                photosAsync.when(
                  loading: () => const SizedBox.shrink(),
                  error: (_, _) => const SizedBox.shrink(),
                  data: (photos) => photos.isEmpty
                      ? const SizedBox.shrink()
                      : PhotoAiResultCard(
                          photo: photos[_selectedPhotoIndex],
                          modelMissing: _e2bInstalled.value == false,
                          onRetry: _retryForPhoto,
                          onReanalyze: _showReanalyzeDialog,
                          onEditInfo: _showEditSheet,
                        ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  /// メタ情報: 食事種別チップ・日時。
  /// 場所は下の行([MealLocationRow])に任せる(自宅タグを二重に出さない)。
  Widget _buildMetaRow(MealLog mealLog, DateFormat dateFormat) {
    final tokens = KokoTokens.of(context);

    return Row(
      children: [
        _buildMealTypeSelector(mealLog),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            dateFormat.format(mealLog.eatenAt),
            textAlign: TextAlign.end,
            style: tokens.numeral.copyWith(
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
              color: tokens.textMuted,
            ),
          ),
        ),
      ],
    );
  }

  /// タップで食事種別を変更できるチップ(記録画面と共通)
  Widget _buildMealTypeSelector(MealLog mealLog) => MealTypeField(
    value: mealLog.mealType,
    onChanged: (selected) => _applyMealType(mealLog, selected),
  );

  Future<void> _applyMealType(MealLog mealLog, MealType selected) =>
      LocalDatabase.updateMealLog(mealLog.copyWith(mealType: selected));

  /// 個別写真のAI解析リトライ。
  /// SnackBarアクションから画面破棄後に呼ばれてもDB更新と解析起動は行われるよう、
  /// ref/context へのアクセスはすべて mounted ガード後に限定する。
  /// [aiHint]/[clearHint] で再解析用キーワードを、[clearUserCorrections] で
  /// 手動修正値のクリアを指定できる(再解析ダイアログから使う)。
  Future<void> _retryForPhoto(
    MealPhoto photo, {
    String? aiHint,
    bool clearHint = false,
    bool clearUserCorrections = false,
  }) async {
    // DB更新 → 解析起動（UIに触れないので画面破棄後でも安全。表示は
    // provider が書き込みを受けて描き直す）
    await LocalDatabase.patchMealPhoto(
      photo.id,
      (cur) => cur.copyWith(
        aiStatus: 'pending',
        // 手で頼んだので、自動でやり直した回数は数え直す
        aiAttempts: 0,
        skipAi: false,
        aiHint: aiHint,
        clearAiHint: clearHint,
        clearUserCorrections: clearUserCorrections,
        // 前の結果に付いていた確からしさと候補は、新しい結果には当てはまらない
        clearConfidence: true,
        clearCandidates: true,
      ),
    );
    unawaited(AiAnalysisService.processPendingPhotos());
  }

  /// 解析済み写真をキーワード付きで再解析する。
  /// キーワードは料理特定のヒントとしてプロンプトに注入され、再解析すると
  /// 手動修正値はクリアされる(AI結果で上書きし直すため)。
  Future<void> _showReanalyzeDialog(MealPhoto photo) async {
    final request = await showReanalyzeDialog(context, photo);
    if (request == null) return;
    await _retryForPhoto(
      photo,
      aiHint: request.hint,
      clearHint: request.hint == null,
      clearUserCorrections: true,
    );
  }

  Future<void> _editPhoto(MealPhoto photo) async {
    final editSource = PhotoEditService.editSourceOf(photo);
    if (editSource == null) {
      // 原本が端末に無い(クラウド同期のころの記録など)
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('写真ファイルが見つかりません')));
      return;
    }

    final initialParams = PhotoEditService.savedParamsFor(photo, editSource);
    final canRestoreOriginal = PhotoEditService.canRestoreOriginal(photo);

    final outcome = await Navigator.push<PhotoEditOutcome>(
      context,
      MaterialPageRoute(
        builder: (_) => PhotoEditorScreen(
          imagePath: editSource,
          initialParams: initialParams,
          canRestoreOriginal: canRestoreOriginal,
        ),
      ),
    );

    if (outcome == null || !mounted) return;

    switch (outcome) {
      case PhotoEditRestoreOriginal():
        await _restoreOriginal(photo);
      case PhotoEditApplied(:final params):
        await _applyEditToPhoto(photo, editSource, params);
    }
  }

  /// 編集を原本へ焼き込み、写真を差し替える
  Future<void> _applyEditToPhoto(
    MealPhoto photo,
    String editSource,
    PhotoEditParams params,
  ) async {
    // 恒等（全リセットで確定）はオリジナル復元と同じ扱い
    if (params.isIdentity) {
      if (photo.originalLocalPath != null &&
          photo.originalLocalPath != photo.localPath) {
        await _restoreOriginal(photo);
      }
      return;
    }

    // 進捗モーダルを出しつつisolateで焼き込み
    final navigator = Navigator.of(context, rootNavigator: true);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const PopScope(
        canPop: false,
        child: AlertDialog(
          content: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              SizedBox(width: 16),
              Text('写真を処理中...'),
            ],
          ),
        ),
      ),
    );

    ({String localPath, String? thumbnailPath})? baked;
    try {
      baked = await PhotoEditService.bake(editSource, params);
    } finally {
      navigator.pop(); // 進捗モーダルを閉じる
    }

    if (!mounted) return;
    if (baked == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('写真の処理に失敗しました')));
      return;
    }

    final updated = await PhotoEditService.replaceWithEdited(
      photo,
      editSource: editSource,
      params: params,
      localPath: baked.localPath,
      thumbnailPath: baked.thumbnailPath,
    );
    if (updated == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('写真を更新しました'),
        action: SnackBarAction(
          label: 'AIで再解析',
          onPressed: () => _retryForPhoto(updated),
        ),
      ),
    );
  }

  /// 編集前の原本に戻す(編集の値を消し、サムネイルを作り直す)
  Future<void> _restoreOriginal(MealPhoto photo) async {
    final restored = await PhotoEditService.restoreOriginal(photo);
    if (restored == null || !mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('オリジナル画像に復元しました')));
  }

  Future<void> _showEditSheet(MealPhoto photo) async {
    final edit = await showPhotoInfoEditSheet(context, photo);
    if (edit == null || !mounted) return;

    // 欄ごとに、いまの行に対して決める:
    // - 開いたときから変えていない欄は、いまの行のまま触らない(開いている
    //   間に確かめの解析で名前が良くなっていたら、そちらを残す)
    // - AIの推定値と同じなら修正として記録しない(値を変えずに保存しただけで
    //   「ユーザー修正済」が付くのを防ぐ)
    // - 空にした欄は修正を消す(AIの推定に戻す)
    T? corrected<T>(T? input, T? shown, T? current, T? estimate) =>
        input == shown ? current : (input == estimate ? null : input);

    await LocalDatabase.patchMealPhoto(photo.id, (cur) {
      // 名前を見たうえで保存したので、確かめは済んだ扱いにする(同じ名前の
      // まま保存しても「絞りきれませんでした」が出続けないように)
      final reviewed = cur.needsNameReview;
      return cur.copyWith(
        clearUserCorrections: true,
        userCorrectedName: corrected(
          edit.name,
          photo.displayName,
          cur.userCorrectedName,
          cur.aiMenuName,
        ),
        userCorrectedPrice: corrected(
          edit.price,
          photo.displayPrice,
          cur.userCorrectedPrice,
          cur.aiEstimatedPrice,
        ),
        userCorrectedCalories: corrected(
          edit.calories,
          photo.displayCalories,
          cur.userCorrectedCalories,
          cur.aiEstimatedCalories,
        ),
        aiConfidence: reviewed ? 'high' : null,
        clearCandidates: reviewed,
      );
    });
  }

  Future<void> _confirmDelete(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('記録を削除'),
        content: const Text('この食事記録を削除しますか？\n写真も一緒に削除されます。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('キャンセル'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            child: const Text('削除'),
          ),
        ],
      ),
    );

    if (confirmed == true && context.mounted) {
      // 先に画面を閉じてから消す。消してから閉じると、この画面も書き込みの
      // 知らせで読み直され、閉じる間際に「記録が見つかりません」が出る
      final mealLogs = ref.read(mealLogsProvider.notifier);
      Navigator.pop(context);
      await mealLogs.deleteMealLog(widget.mealLogId);
    }
  }
}
