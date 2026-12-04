import 'package:flutter_test/flutter_test.dart';
import 'package:koko_meshi/services/backup_service.dart';

void main() {
  group('BackupManifest', () {
    test('往復でフィールドが保持される', () {
      const m = BackupManifest(
        formatVersion: 1,
        appVersion: '0.7.0',
        exportedAt: '2026-07-20T10:00:00.000',
        baseDocsPath: '/data/app_flutter',
        dbFileName: 'koko_meshi.db',
      );
      final parsed = BackupManifest.tryParse(
          '{"formatVersion":1,"appVersion":"0.7.0",'
          '"exportedAt":"2026-07-20T10:00:00.000",'
          '"baseDocsPath":"/data/app_flutter","dbFileName":"koko_meshi.db"}');
      expect(parsed, isNotNull);
      expect(parsed!.formatVersion, m.formatVersion);
      expect(parsed.appVersion, m.appVersion);
      expect(parsed.baseDocsPath, m.baseDocsPath);
      expect(parsed.dbFileName, m.dbFileName);
    });

    test('formatVersion欠損や不正JSONはnull', () {
      expect(BackupManifest.tryParse('{"appVersion":"x"}'), isNull);
      expect(BackupManifest.tryParse('not json'), isNull);
      expect(BackupManifest.tryParse('{"formatVersion":"1"}'), isNull);
    });
  });
}
