import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// 縦向きの前提で作った画面を、開いている間だけ縦に固定する。
///
/// 一覧・地図・詳細などは横向きに対応しているが、写真の編集(横では
/// キャンバスがほとんど残らない)・カメラ・取り込み・場所の編集は縦向きで
/// しか組んでいない。これらを開いている間は縦にし、閉じたら元に戻す。
///
/// 取り込みからエディタを開くように重なることがあるので、開いている数を
/// 数え、最後の1つが閉じたときに戻す。
mixin PortraitLock<T extends StatefulWidget> on State<T> {
  static int _open = 0;

  @override
  void initState() {
    super.initState();
    if (_open++ == 0) {
      SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.portraitUp,
      ]);
    }
  }

  @override
  void dispose() {
    // 空にすると、アプリの設定(Info.plist・マニフェスト)の向きに戻る
    if (--_open == 0) SystemChrome.setPreferredOrientations(const []);
    super.dispose();
  }
}
