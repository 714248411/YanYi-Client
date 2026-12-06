import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/assist/connection_page.dart';
import 'package:localsend_app/web_helper/mailbox.dart';
import 'package:localsend_app/web_helper/service.dart';
import 'package:localsend_isolates/model/device.dart';

void main() {
  setUp(() {
    for (final name in ['A', 'B']) {
      mailHelper.peers[name] = BrowserPeer('设备 $name', '');
      mailHelper.nativeAddresses[name] = Device.empty
          .copyWith(
            alias: '设备 $name',
            ip: name == 'A' ? '192.168.1.2' : '192.168.1.3',
            https: true,
            port: 53317,
            fingerprint: name,
          )
          .toJson();
      mailHelper.onlineNativeKeys.add(name);
    }
  });
  tearDown(() {
    mailHelper.peers.clear();
    mailHelper.nativeAddresses.clear();
    mailHelper.onlineNativeKeys.clear();
  });
  testWidgets('connection first: selecting peers and direction waits for Connect, then returns fresh online targets', (tester) async {
    AssistConnectionChoice? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await Navigator.of(context).push<AssistConnectionChoice>(MaterialPageRoute(builder: (_) => const AssistConnectionPage()));
            },
            child: const Text('开始'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('开始'));
    await tester.pumpAndSettle();
    expect(find.text('远程协助'), findsOneWidget);
    if (Platform.isAndroid || Platform.isWindows) expect(find.text('手柄模式2'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, '连接')).onPressed, isNull);
    await tester.tap(find.text('设备 A'));
    await tester.pump();
    await tester.tap(find.text('设备 B'));
    await tester.pump();
    expect(result, isNull);
    expect(find.text('已选择 2 台 · 对方同意后连接'), findsOneWidget);
    await tester.tap(find.text('受对方控制'));
    await tester.pump();
    expect(find.text('已选择 1 台 · 对方同意后连接'), findsOneWidget);
    await tester.tap(find.text('连接'));
    await tester.pumpAndSettle();
    expect(result!.controlRemote, false);
    expect(result!.devices.length, 1);
    expect(result!.devices.single.channels.single, isA<HttpChannel>());
  });
  testWidgets('offline selection cannot connect and portrait layout remains usable', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: AssistConnectionPage(initialPeerKey: 'A')));
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, '连接')).onPressed, isNotNull);
    mailHelper.onlineNativeKeys.remove('A');
    mailRevision.value++;
    await tester.pump();
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, '连接')).onPressed, isNull);
    expect(tester.takeException(), isNull);
  });
}
