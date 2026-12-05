import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koko_meshi/widgets/portrait_lock.dart';

class _Portrait extends StatefulWidget {
  const _Portrait({required this.child});
  final Widget child;

  @override
  State<_Portrait> createState() => _PortraitState();
}

class _PortraitState extends State<_Portrait> with PortraitLock {
  @override
  Widget build(BuildContext context) => widget.child;
}

/// 縦向き前提の画面は、開いている間だけ縦に固定する
void main() {
  testWidgets('重ねて開いても、最後の1つを閉じたときに元の向きへ戻す', (tester) async {
    final calls = <List<Object?>>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'SystemChrome.setPreferredOrientations') {
          calls.add(List<Object?>.from(call.arguments as List));
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );

    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(navigatorKey: navigator, home: const Text('一覧')),
    );

    Route<void> portrait(String name) =>
        MaterialPageRoute(builder: (_) => _Portrait(child: Text(name)));

    // 取り込み → エディタ
    navigator.currentState!.push(portrait('取り込み'));
    await tester.pumpAndSettle();
    navigator.currentState!.push(portrait('エディタ'));
    await tester.pumpAndSettle();
    expect(calls, [
      ['DeviceOrientation.portraitUp'],
    ]);

    // エディタを閉じても、取り込みが開いている間は縦のまま
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(calls, hasLength(1));

    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(calls.last, isEmpty);
    expect(find.text('一覧'), findsOneWidget);
  });
}
