import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:koko_meshi/services/serial_lease.dart';

/// 端末内AIのモデルは1組しか持てない。解析・振り返り・ベンチが同時に
/// 使うと、互いのチャットを閉じたり、使っている最中に解放したりする。
void main() {
  test('同時に頼んでも、1人ずつ順に使う', () async {
    final lease = SerialLease(onIdle: () async {});
    final log = <String>[];
    final firstStarted = Completer<void>();
    final releaseFirst = Completer<void>();

    final first = lease.run(() async {
      log.add('1 start');
      firstStarted.complete();
      await releaseFirst.future;
      log.add('1 end');
    });
    await firstStarted.future;
    final second = lease.run(() async => log.add('2'));

    // 1人目が使っている間、2人目は待つ
    await Future<void>.delayed(Duration.zero);
    expect(log, ['1 start']);
    expect(lease.isBusy, isTrue);

    releaseFirst.complete();
    await Future.wait([first, second]);
    expect(log, ['1 start', '1 end', '2']);
    expect(lease.isBusy, isFalse);
  });

  test('前の人が失敗しても、次の人は使える', () async {
    final lease = SerialLease(onIdle: () async {});
    await expectLater(
      lease.run<void>(() async => throw StateError('load failed')),
      throwsStateError,
    );
    expect(await lease.run(() async => 'ok'), 'ok');
  });

  // 猶予の時計は testWidgets の偽の時計で進める
  testWidgets('使い終わって猶予のあいだ誰も来なければ手放す', (tester) async {
    var released = 0;
    final lease = SerialLease(onIdle: () async => released++);

    await lease.run(() async {}, releaseAfter: const Duration(minutes: 3));
    await tester.pump(const Duration(minutes: 2));
    expect(released, 0);
    await tester.pump(const Duration(minutes: 2));
    expect(released, 1);
  });

  testWidgets('猶予のうちに次の人が来たら手放さない', (tester) async {
    var released = 0;
    final lease = SerialLease(onIdle: () async => released++);

    await lease.run(() async {}, releaseAfter: const Duration(minutes: 3));
    await tester.pump(const Duration(minutes: 1));
    // 続けて使う人。終わるまで手放さない
    final hold = Completer<void>();
    final second =
        lease.run(() => hold.future, releaseAfter: const Duration(minutes: 3));
    await tester.pump(const Duration(minutes: 5));
    expect(released, 0);

    hold.complete();
    await second;
    await tester.pump(const Duration(minutes: 3));
    expect(released, 1);
  });

  test('猶予が0なら、使い終わってすぐ手放す', () async {
    var released = 0;
    final lease = SerialLease(onIdle: () async => released++);
    await lease.run(() async {});
    await Future<void>.delayed(Duration.zero);
    expect(released, 1);
  });

  test('手放している途中に来た人は、手放し終わってから使う', () async {
    final log = <String>[];
    final releasing = Completer<void>();
    final lease = SerialLease(onIdle: () async {
      log.add('release start');
      await releasing.future;
      log.add('release end');
    });

    await lease.run(() async => log.add('1'));
    await Future<void>.delayed(Duration.zero);
    final second = lease.run(() async => log.add('2'));
    await Future<void>.delayed(Duration.zero);
    expect(log, ['1', 'release start']);

    releasing.complete();
    await second;
    expect(log, ['1', 'release start', 'release end', '2']);
  });
}
