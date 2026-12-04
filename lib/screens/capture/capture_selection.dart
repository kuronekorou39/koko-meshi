import 'package:image_picker/image_picker.dart' show XFile;

import '../../models/meal_type.dart';
import '../../services/photo_grouping.dart';
import '../editor/photo_edit_core.dart';

/// 選んだ写真1枚。原本はそのまま持ち、編集は値だけ持つ(保存するときに
/// 焼き込む)
class SelectedPhoto {
  SelectedPhoto(this.originalFile);

  final XFile originalFile;

  /// 編集の値(v2)。null なら未編集
  PhotoEditParams? editParams;

  DateTime? exifDateTime;
  double? exifLatitude;
  double? exifLongitude;

  /// 見た目に影響する編集があるか（保存時に焼き込む対象か）
  bool get hasEdits => editParams != null && !editParams!.isIdentity;
}

/// 1つの食事として保存する写真の束。
///
/// 写真は添え字ではなく実体で持つ。添え字で持つと、写真を1枚消しただけで
/// どの組がどの写真を指しているかが崩れる。
class PhotoGroup {
  PhotoGroup(this.photos, {this.mealType = MealType.unset});

  final List<SelectedPhoto> photos;
  MealType mealType;

  /// 組の代表(一番古い1枚)。種別を引き継ぐときの鍵に使う
  SelectedPhoto get representative => photos.first;

  /// 組の日時。撮影日時の分かる一番古い写真の時刻。
  /// 分からない組は null(推測した時刻を本物のように見せない)
  DateTime? get shotAt {
    final times =
        photos.map((p) => p.exifDateTime).whereType<DateTime>().toList()
          ..sort();
    return times.firstOrNull;
  }

  /// 組の位置。GPSを持つ一番古い写真のもの。
  ///
  /// 出どころは写真のEXIFだけ。端末の現在位置は使わない(取り込んだ写真の
  /// 食事の場所ではないため)。
  ({double lat, double lng})? get position {
    final withGps =
        photos
            .where((p) => p.exifLatitude != null && p.exifLongitude != null)
            .toList()
          ..sort(
            (a, b) => (a.exifDateTime ?? DateTime(9999)).compareTo(
              b.exifDateTime ?? DateTime(9999),
            ),
          );
    final source = withGps.firstOrNull;
    if (source == null) return null;
    return (lat: source.exifLatitude!, lng: source.exifLongitude!);
  }
}

/// 選んだ写真と、それを食事ごとに分けた組。
///
/// 組は**状態として持つ**。毎回導出する作りだと、利用者が組を束ねた瞬間に
/// 並びが変わり、種別が別の組へ移ってしまう。まとめる/分ける操作を
/// そのまま反映できるように、ここを唯一の持ち主にする。
class CaptureSelection {
  /// 選んだ順の写真
  final List<SelectedPhoto> photos = [];

  /// 食事ごとの組。新しい順(一覧・ファイル選択と同じ向き)
  List<PhotoGroup> get groups => _groups;
  List<PhotoGroup> _groups = [];

  bool get isEmpty => photos.isEmpty;

  /// 写真を足して組み直す
  void addAll(Iterable<SelectedPhoto> items) {
    photos.addAll(items);
    regroup();
  }

  /// 写真を外して組み直す
  void remove(SelectedPhoto item) {
    photos.remove(item);
    regroup();
  }

  /// 写真の増減や撮影日時の読み込みに合わせて組を作り直す。
  ///
  /// 利用者が手で束ねた結果は写真が変わると意味を失うので、自動判定に
  /// 戻す。種別だけは代表写真が同じ組へ引き継ぐ(選び直す手間を省く)。
  void regroup() {
    final previousTypes = {
      for (final g in _groups) g.representative: g.mealType,
    };

    final indexGroups = groupShots([
      for (final p in photos)
        GroupableShot(
          shotAt: p.exifDateTime,
          latitude: p.exifLatitude,
          longitude: p.exifLongitude,
        ),
    ]);

    _groups = [
      for (final indices in indexGroups)
        PhotoGroup([for (final i in indices) photos[i]]),
      // groupShots は古い順に返す。画面は新しい順に並べるので、ここで
      // 逆さにして保持と表示の向きを揃える
    ].reversed.toList();
    for (final g in _groups) {
      final carried = previousTypes[g.representative];
      if (carried != null) g.mealType = carried;
    }
  }

  /// すぐ上の組と1つにまとめる。
  /// 新しい順に並んでいるので、上は「より新しい組」になる
  void mergeWithAbove(int position) {
    if (position <= 0 || position >= _groups.length) return;
    final moved = _groups.removeAt(position);
    final target = _groups[position - 1];
    target.photos.addAll(moved.photos);
    // 代表(=一番古い1枚)から記録の日時を決めるので、並べ直しておく
    _sortByTime(target.photos);
  }

  /// 1枚ずつの組に分ける(種別はそれぞれへ引き継ぐ)
  void split(int position) {
    if (position < 0 || position >= _groups.length) return;
    final target = _groups[position];
    if (target.photos.length < 2) return;
    _groups.replaceRange(position, position + 1, [
      for (final photo in target.photos)
        PhotoGroup([photo], mealType: target.mealType),
    ]);
  }

  /// 保存に回す写し。保存の途中で組が書き換わっても食い違わないように
  List<PhotoGroup> snapshot() => [
    for (final g in _groups)
      PhotoGroup(List.of(g.photos), mealType: g.mealType),
  ];

  /// 古い順に並べる。日時が分からないものは後ろへ送る
  static void _sortByTime(List<SelectedPhoto> photos) {
    photos.sort((a, b) {
      final at = a.exifDateTime;
      final bt = b.exifDateTime;
      if (at == null && bt == null) return 0;
      if (at == null) return 1;
      if (bt == null) return -1;
      return at.compareTo(bt);
    });
  }
}
