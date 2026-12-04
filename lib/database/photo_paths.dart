import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// 写真ファイルのパスを、DBに書く形とファイルを開く形とで読み替える。
///
/// DBにはドキュメントディレクトリからの相対パス(`photos/<id>.jpg`)を書き、
/// 読むときに今のドキュメントディレクトリを前に付ける。iOS はアプリの更新や
/// 端末の復元でコンテナのパス(`…/Application/<UUID>/Documents`)が変わる。
/// 絶対パスで書いておくと、更新したとたんに全部の写真が開けなくなる。
///
/// アプリは Android と iOS でしか動かないので、パスは POSIX の形で扱う
/// (Windows で走らせるテストでも結果が同じになるように)。
class PhotoPaths {
  PhotoPaths._();

  static final _posix = p.posix;

  /// 写真とサムネを置くディレクトリ(ドキュメントディレクトリの直下)
  static const _fileDirs = {'photos', 'thumbnails'};

  static String? _docs;

  /// ドキュメントディレクトリを覚える。行を読む前・DBの移行の前に要るので、
  /// [LocalDatabase] がDBを開くときに呼ぶ
  static Future<void> init() async {
    _docs ??= (await getApplicationDocumentsDirectory()).path;
  }

  /// テスト用: ドキュメントディレクトリを差し替える(null で未設定に戻す)
  @visibleForTesting
  static void setDocsForTest(String? docs) => _docs = docs;

  /// DBに書く形。ドキュメントディレクトリの下のファイルなら相対パスにする。
  ///
  /// 前のコンテナの絶対パス(更新前に書いた行、ほかの端末のバックアップ)も
  /// 相対パスに直す。[formerDocs] はそのときのドキュメントディレクトリ
  /// (バックアップの manifest に書いてある)。分からなくても、
  /// `…/<ドキュメントディレクトリの名前>/photos/<ファイル>` の形なら、
  /// 同じ置き場所のファイルとみなす。どれにも当たらなければそのまま返す
  static String toStored(String path, {String? formerDocs}) {
    if (!_posix.isAbsolute(path)) return path;
    for (final base in [?_docs, ?formerDocs]) {
      if (base.isNotEmpty && _posix.isWithin(base, path)) {
        return _posix.relative(path, from: base);
      }
    }
    final docs = _docs;
    if (docs == null) return path;
    final parts = _posix.split(path);
    if (parts.length >= 3 &&
        _fileDirs.contains(parts[parts.length - 2]) &&
        parts[parts.length - 3] == _posix.basename(docs)) {
      return _posix.join(parts[parts.length - 2], parts.last);
    }
    return path;
  }

  /// DBの値から、ファイルを開くパスにする。
  ///
  /// 前のコンテナの絶対パスのまま残っている行も、今の置き場所に読み替える
  static String resolve(String stored) {
    final docs = _docs;
    // URL(クラウド同期のころの値)はパスではないので触らない
    if (docs == null || stored.isEmpty || stored.contains('://')) {
      return stored;
    }
    final relative = toStored(stored);
    return _posix.isAbsolute(relative) ? relative : _posix.join(docs, relative);
  }
}
