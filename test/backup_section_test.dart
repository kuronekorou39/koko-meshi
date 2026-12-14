import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koko_meshi/screens/settings/backup_section.dart';

/// 決めたファイルを「選んだ」ことにし、写しを片づけた回数を数える
class _FakePicker extends FilePicker {
  _FakePicker(this.files);

  final List<PlatformFile> files;
  int cleared = 0;

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = false,
    int compressionQuality = 0,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async => FilePickerResult(files);

  @override
  Future<bool?> clearTemporaryFiles() async {
    cleared++;
    return true;
  }
}

void main() {
  late Directory tmp;

  setUp(() => tmp = Directory.systemTemp.createTempSync('backup_section'));
  tearDown(() => tmp.deleteSync(recursive: true));

  PlatformFile fileOf(String name, List<int> bytes) {
    final file = File('${tmp.path}/$name')..writeAsBytesSync(bytes);
    return PlatformFile(name: name, size: bytes.length, path: file.path);
  }

  Future<_FakePicker> tapRestore(
    WidgetTester tester,
    List<PlatformFile> files,
  ) async {
    final picker = _FakePicker(files);
    FilePicker.platform = picker;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: BackupSection(stats: null, onRestored: () {})),
      ),
    );
    await tester.tap(find.text('バックアップから復元'));
    await tester.pumpAndSettle();
    return picker;
  }

  testWidgets('読めないzipを選んだら断り、写しを片づける', (tester) async {
    final picker = await tapRestore(tester, [
      fileOf('broken.zip', List.filled(4096, 0)),
    ]);
    expect(find.text('このアプリで読み込めるバックアップではありません'), findsOneWidget);
    expect(picker.cleared, 1);
  });

  testWidgets('zipでないファイルでも写しを片づける', (tester) async {
    final picker = await tapRestore(tester, [
      fileOf('photo.jpg', [1, 2, 3]),
    ]);
    expect(find.text('zipファイルを選んでください'), findsOneWidget);
    expect(picker.cleared, 1);
  });

  testWidgets('確かめる画面でやめたら、そのあとで写しを片づける', (tester) async {
    final manifest = utf8.encode(
      jsonEncode({
        'formatVersion': 2,
        'appVersion': '1.0.0',
        'exportedAt': '2026-12-07T01:04:18.000',
        'baseDocsPath': '/docs',
        'dbFileName': 'koko_meshi.db',
      }),
    );
    final zip = ZipEncoder().encode(
      Archive()..addFile(ArchiveFile('manifest.json', manifest.length, manifest)),
    );
    final picker = await tapRestore(tester, [fileOf('backup.zip', zip)]);
    expect(find.textContaining('2026-12-07 01:04:18'), findsOneWidget);
    expect(picker.cleared, 0);

    await tester.tap(find.text('キャンセル'));
    await tester.pumpAndSettle();
    expect(picker.cleared, 1);
  });

  testWidgets('写すのに失敗して空の一覧が返っても落ちない', (tester) async {
    await tapRestore(tester, []);
    expect(tester.takeException(), isNull);
  });
}
