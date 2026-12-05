import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'app.dart';
import 'services/ai_analysis_service.dart';
import 'services/app_settings_service.dart';
import 'services/device_capability.dart';
import 'services/legacy_photo_cache.dart';
import 'services/photo_file_sweep.dart';
import 'services/backup_service.dart';

/// 同梱フォントは SIL Open Font License 1.1。再配布にあたりライセンス本文を
/// アプリのライセンス画面(showLicensePage)に出す。
void _registerFontLicenses() {
  LicenseRegistry.addLicense(() async* {
    for (final font in AppFont.values) {
      final family = font.family;
      if (family == null) continue;
      final text =
          await rootBundle.loadString('assets/fonts/$family/OFL.txt');
      yield LicenseEntryWithLineBreaks([family], text);
    }
  });
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await dotenv.load(fileName: '.env');
  await initializeDateFormatting('ja');

  await AppSettings.init();
  // 端末内AIが動くかは表示にもDL導線にも効くので、画面を出す前に確定させる
  await DeviceCapability.init();
  _registerFontLicenses();

  runApp(
    const ProviderScope(
      child: KokoMeshiApp(),
    ),
  );

  unawaited(_tidyPhotoFiles());
}

/// 写真のファイルの片づけ(どれも一度だけ)。
///
/// 順に走らせる。並べて走らせると、取り込んでいる途中の原本を、掃除が
/// 「どの記録も指していない」と見て消してしまう
Future<void> _tidyPhotoFiles() async {
  // クラウド同期のころに取り寄せた原本を、OS に消されないうちに取り込む。
  // 写真が無くて解析をあきらめていた記録が戻るので、解析を回し直す
  // (起動時の解析はもう走り終えていることがある)
  if (await LegacyPhotoCache.rescueOnce() > 0) {
    unawaited(AiAnalysisService.processPendingPhotos().catchError(
        (Object e) => debugPrint('[AI] 解析を始められませんでした: $e')));
  }
  // 前の版で記録を消したときに残った写真のファイルを片づける
  await PhotoFileSweep.runOnce();
  // 前に書き出したバックアップのzip(大きい)を消す
  await BackupService.deleteOldExports();
}
