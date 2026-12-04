import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:koko_meshi/services/gemma_ondevice_service.dart';
import 'package:path/path.dart' as p;

/// iOS の端末内AIモデル(2.4GB)は、前の版では Documents に置いていた
/// (iCloud バックアップに載る)。置き場所を移すときに、落とし直させない。
void main() {
  late Directory root;
  late Directory documents;
  late Directory support;

  File put(Directory dir, String name, String body) =>
      File(p.join(dir.path, name))
        ..createSync(recursive: true)
        ..writeAsStringSync(body);

  setUp(() {
    root = Directory.systemTemp.createTempSync('models');
    documents = Directory(p.join(root.path, 'Documents', 'models'));
    support = Directory(p.join(root.path, 'Application Support', 'models'))
      ..createSync(recursive: true);
  });
  tearDown(() => root.deleteSync(recursive: true));

  test('前の置き場所のモデルと途中のDLを、そのまま移す', () async {
    put(documents, 'gemma.litertlm', 'model');
    put(documents, 'gemma.litertlm.part', 'partial');

    await GemmaOnDeviceService.moveModelFiles(documents, support);

    expect(File(p.join(support.path, 'gemma.litertlm')).readAsStringSync(),
        'model');
    expect(File(p.join(support.path, 'gemma.litertlm.part')).existsSync(),
        isTrue, reason: '続きから落とせる');
    expect(documents.existsSync(), isFalse, reason: '空になった置き場所は消す');
  });

  test('移した先に同じものがあれば、前の置き場所の分を消す(二重に持たない)',
      () async {
    put(documents, 'gemma.litertlm', 'old');
    put(support, 'gemma.litertlm', 'new');

    await GemmaOnDeviceService.moveModelFiles(documents, support);

    expect(File(p.join(support.path, 'gemma.litertlm')).readAsStringSync(),
        'new');
    expect(documents.existsSync(), isFalse);
  });

  test('前の置き場所が無ければ何もしない', () async {
    await GemmaOnDeviceService.moveModelFiles(documents, support);
    expect(support.listSync(), isEmpty);
  });
}
