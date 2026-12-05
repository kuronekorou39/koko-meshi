import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

import '../../services/ai_analysis_service.dart';
import '../../services/location_service.dart';
import '../../services/photo_service.dart';
import '../../theme/app_theme.dart';
import '../editor/photo_edit_core.dart';
import '../editor/photo_editor_screen.dart';
import 'capture_save.dart';
import 'capture_selection.dart';
import 'capture_widgets.dart';
import '../../widgets/portrait_lock.dart';

/// ライブラリから選んだ写真を、食事ごとに分けて記録する画面
class CaptureScreen extends ConsumerStatefulWidget {
  final List<XFile>? initialPhotos;

  const CaptureScreen({super.key, this.initialPhotos});

  @override
  ConsumerState<CaptureScreen> createState() => _CaptureScreenState();
}

class _CaptureScreenState extends ConsumerState<CaptureScreen>
    with PortraitLock {
  final _selection = CaptureSelection();
  bool _saving = false;
  bool _aiEnabled = true; // AI解析ON/OFF

  /// 渡された写真の撮影日時と位置(EXIF)を読んでいる間。
  ///
  /// 読み終えるまでは組が決まらない。その間に保存を許すと、組が空のまま
  /// 0件で保存されて写真が消えるので、保存を止めておく
  bool _loadingExif = false;

  // 位置・日時。
  //
  // この画面は取り込んだ(過去の)写真だけを扱う。端末の現在位置は「いま
  // 画面を開いている場所」でしかなく、過去の食事の場所ではないので取らない。
  // カメラで撮ってその場で記録する経路は CameraScreen 側が担っている。
  late DateTime _capturedAt;

  /// 逆ジオコーディングの結果を覚えておく。
  /// build のたびに引き直すと、住所が出るまで表示が定まらない
  final Map<String, String?> _addressCache = {};

  @override
  void initState() {
    super.initState();
    _capturedAt = DateTime.now();
    final initial = widget.initialPhotos;
    if (initial != null && initial.isNotEmpty) {
      // 組は写真と常に揃えておく(空の組のまま保存すると0件になる)。
      // 日時と位置を読み終えたら、それを見て組み直す
      _selection.addAll(initial.map(SelectedPhoto.new));
      _loadingExif = true;
      _readExifForInitialPhotos();
    }
  }

  Future<void> _readExifForInitialPhotos() async {
    try {
      // 読んでいる間にも写真の追加・削除はできるので、写しを回す
      // (元のリストを回すと、await の間に増減したところで例外になる)
      for (final item in List.of(_selection.photos)) {
        await _readExif(item);
      }
    } finally {
      if (mounted) {
        setState(() {
          _loadingExif = false;
          _selection.regroup();
        });
      }
    }
  }

  /// 写真の撮影日時と位置(EXIF)を読む
  static Future<void> _readExif(SelectedPhoto item) async {
    final exif = await PhotoService.readExifData(item.originalFile.path);
    if (exif.hasDateTime) item.exifDateTime = exif.dateTime;
    if (exif.hasLocation) {
      item.exifLatitude = exif.latitude;
      item.exifLongitude = exif.longitude;
    }
  }

  /// 住所を引く。一度引いたものは覚えておき、次からは即座に返す
  Future<String?> _addressFor(double lat, double lng) async {
    final key = '${lat.toStringAsFixed(5)},${lng.toStringAsFixed(5)}';
    if (_addressCache.containsKey(key)) return _addressCache[key];
    final address = await LocationService.getAddress(lat, lng);
    _addressCache[key] = address;
    return address;
  }

  @override
  Widget build(BuildContext context) {
    final dateFormat = DateFormat('yyyy/M/d (E) HH:mm', 'ja');
    // 保存ボタンの文言にも使うので先に出しておく
    final groups = _selection.groups;

    return Scaffold(
      appBar: AppBar(title: const Text('食事を記録')),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 写真から下は流し込み。写真の高さは枚数で決まるので、
            // 固定の枠に押し込めず内容なりに積む。
            // 保存中は触らせない。組や写真を書き換えると保存の途中で
            // 食い違い、足した写真は保存されないまま画面が閉じる
            Expanded(
              child: AbsorbPointer(
                absorbing: _saving,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                  children: [
                    // 1件でも複数でも同じ形にする。件数で画面の作りが変わると
                    // 見え方が揃わず、どこに何があるのか覚えられない。
                    // 0件のときは「ライブラリから追加」だけを出す(同じことを
                    // する大きなボタンを重ねて置かない)
                    if (!_selection.isEmpty) ...[
                      // 組は撮影日時と位置を読み終えるまで決まらない
                      if (_loadingExif)
                        _buildLoadingPhotos()
                      else
                        _buildGroupSections(groups, dateFormat),
                      const SizedBox(height: 12),
                    ],
                    AddPhotoButton(onPressed: _pickFromLibrary),
                  ],
                ),
              ),
            ),

            // 保存ボタン + AI解析トグル(常に手の届く位置に置く)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Row(
                children: [
                  AiToggleButton(
                    enabled: _aiEnabled,
                    // 保存中に切り替えると、途中の写真から設定が変わる
                    onToggle: _saving
                        ? null
                        : () => setState(() => _aiEnabled = !_aiEnabled),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _selection.isEmpty || _saving || _loadingExif
                          ? null
                          : _save,
                      icon: _saving || _loadingExif
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.check),
                      // 何件になるのかを押す前に見せる
                      label: Text(
                        _saving
                            ? '保存中...'
                            : _loadingExif
                            ? '読み込み中...'
                            : groups.length > 1
                            ? '${groups.length}件を保存'
                            : '保存',
                      ),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(56),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 組ごとのセクション。
  ///
  /// 別の食事として別々に保存されることが、見て分かるようにする。日時・場所・
  /// 種別を組ごとに持たせるのが目的なので、それぞれを枠の中に収める。
  Widget _buildGroupSections(List<PhotoGroup> groups, DateFormat dateFormat) {
    final tokens = KokoTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 分かれたときだけ、なぜ分かれたのかを書く
        if (groups.length > 1)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              children: [
                Icon(Icons.call_split, size: 15, color: tokens.textMuted),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '撮影日時と場所から${groups.length}件の食事に分けました。'
                    'それぞれ別の記録として保存します',
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.4,
                      color: tokens.textMuted,
                    ),
                  ),
                ),
              ],
            ),
          ),
        for (final (i, group) in groups.indexed) ...[
          PhotoGroupCard(
            group: group,
            dateFormat: dateFormat,
            addressFor: _addressFor,
            onMealTypeChanged: (type) => setState(() => group.mealType = type),
            onMergeWithAbove: i > 0
                ? () => setState(() => _selection.mergeWithAbove(i))
                : null,
            onSplit: () => setState(() => _selection.split(i)),
            onEditPhoto: _editPhoto,
            onRemovePhoto: _removePhoto,
          ),
          if (i < groups.length - 1) const SizedBox(height: 12),
        ],
      ],
    );
  }

  /// 撮影日時と位置を読んでいる間の表示。組はまだ決まらないので、写真だけを
  /// 並べる(消す・編集するはこの間もできる)
  Widget _buildLoadingPhotos() {
    final tokens = KokoTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(
            children: [
              const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '撮影日時と場所を読み込んでいます…',
                  style: TextStyle(fontSize: 11.5, color: tokens.textMuted),
                ),
              ),
            ],
          ),
        ),
        CapturePhotoGrid(
          photos: _selection.photos,
          onEdit: _editPhoto,
          onRemove: _removePhoto,
        ),
      ],
    );
  }

  void _removePhoto(SelectedPhoto item) =>
      setState(() => _selection.remove(item));

  Future<void> _pickFromLibrary() async {
    final picked = await PhotoService.pickPhotos();
    if (picked.isEmpty) return;

    final items = [for (final photo in picked) SelectedPhoto(photo)];
    for (final item in items) {
      await _readExif(item);
    }

    if (!mounted) return;
    setState(() => _selection.addAll(items));
  }

  Future<void> _editPhoto(SelectedPhoto item) async {
    final outcome = await Navigator.push<PhotoEditOutcome>(
      context,
      MaterialPageRoute(
        builder: (_) => PhotoEditorScreen(
          imagePath: item.originalFile.path,
          initialParams: item.editParams,
        ),
      ),
    );
    if (outcome is PhotoEditApplied && mounted) {
      setState(() {
        // 恒等（編集なし）で確定された場合は未編集扱いに戻す
        item.editParams = outcome.params.isIdentity ? null : outcome.params;
      });
    }
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    // 画面を閉じた後に通知を出すため、アプリ直下のMessengerを先に掴んでおく
    final messenger = ScaffoldMessenger.of(context);

    final saved = <PhotoGroup>[];
    try {
      final bakeFailures = await saveCapturedGroups(
        _selection.snapshot(),
        aiEnabled: _aiEnabled,
        fallbackEatenAt: _capturedAt,
        onGroupSaved: saved.add,
      );

      // 写し終えたので、ライブラリから選んだときの一時的な写しは要らない
      unawaited(
        PhotoService.deleteTemporary(
          _selection.photos.map((item) => item.originalFile.path),
        ),
      );

      // 一覧は書き込みの知らせで読み直される
      if (mounted) context.pop();

      // 焼き込みに失敗した写真があれば通知（オリジナルで保存済み）
      if (bakeFailures > 0) {
        messenger.showSnackBar(
          SnackBar(
            content: Text('$bakeFailures枚の写真は編集を反映できませんでした（非対応の画像形式の可能性）'),
          ),
        );
      }

      // --- 以下バックグラウンド処理（画面はすでに閉じている） ---

      // AI解析（端末内Gemma）
      await AiAnalysisService.processPendingPhotos();
    } catch (e) {
      if (mounted) {
        // 保存できた組は画面から外す。残したままだと、保存し直したときに
        // 同じ記録がもう1件できる
        setState(() {
          for (final group in saved) {
            group.photos.forEach(_selection.remove);
          }
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              saved.isEmpty
                  ? '保存に失敗しました: $e'
                  : '${saved.length}件は保存しました。残りの保存に失敗しました: $e',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
}
