import 'dart:async';

import 'package:flutter/foundation.dart';

/// 1つしか持てない重い資源(端末内AIのモデル)を、1人ずつ順に貸し出す。
///
/// 使い終わって誰も待っていなければ、決めた猶予のあとに [onIdle] で資源を
/// 手放す。手放す処理も貸し出しと同じ列に並ぶので、使っている最中に
/// 手放されることは無い。
class SerialLease {
  SerialLease({required this.onIdle});

  /// 誰も使わなくなったときに呼ぶ(資源の解放)
  final Future<void> Function() onIdle;

  /// 最後に並んだ人が終わると完了する
  Future<void> _tail = Future.value();

  /// 使っている人と、順番を待っている人の数
  int _users = 0;

  Timer? _idleTimer;

  /// 使っている、または順番を待っている人がいるか
  bool get isBusy => _users > 0;

  /// 順番が来たら [body] を実行する。前の人が使っている間は待つ。
  ///
  /// 終わったあと、[releaseAfter] のあいだ誰も来なければ [onIdle] を呼ぶ
  /// (0なら、他に誰も並んでいなければすぐに)。
  Future<T> run<T>(
    Future<T> Function() body, {
    Duration releaseAfter = Duration.zero,
  }) async {
    _users++;
    _idleTimer?.cancel();
    _idleTimer = null;
    try {
      return await _inTurn(body);
    } finally {
      _users--;
      if (_users == 0) {
        if (releaseAfter == Duration.zero) {
          unawaited(_releaseIfIdle());
        } else {
          _idleTimer = Timer(releaseAfter, () => unawaited(_releaseIfIdle()));
        }
      }
    }
  }

  Future<void> _releaseIfIdle() => _inTurn(() async {
        // 手放す順番を待つ間に次の人が来ていたら、その人が使うので残す
        if (_users > 0) return;
        try {
          await onIdle();
        } catch (e) {
          debugPrint('[SerialLease] release failed: $e');
        }
      });

  /// 前の人が終わってから [body] を実行する
  Future<T> _inTurn<T>(Future<T> Function() body) {
    final previous = _tail;
    final done = Completer<void>();
    _tail = done.future;
    return previous.then((_) => body()).whenComplete(done.complete);
  }
}
