import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/assist/assist_page.dart';

class _Page extends AssistPage {
  @override
  State<AssistPage> createState() => _State();
}

class _State extends AssistState {
  int opened = 0;
  @override
  Future<void> openEditor() async {
    opened++;
  }
}

void main() {
  testWidgets('preparing waits, approval opens viewer immediately, disconnect carries a reason', (tester) async {
    await tester.pumpWidget(MaterialApp(home: _Page()));
    final state = tester.state<_State>(find.byType(_Page));
    await tester.runAsync(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final connected = Completer<WebSocket>();
      server.listen((r) async {
        connected.complete(await WebSocketTransformer.upgrade(r));
      });
      final controller = await WebSocket.connect('ws://127.0.0.1:${server.port}');
      final controlled = await connected.future;
      final messages = <dynamic>[];
      controlled.listen(messages.add);
      try {
        state.watchRemote(controller, state.epoch);
        controlled.add('preparing');
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(state.opened, 0);
        expect(state.accepted, false);
        controlled.add('screen');
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(state.accepted, true);
        expect(state.choosing, false);
        expect(state.opened, 1);
        expect(messages, containsAll(['input-caps', 'preview-caps', 'poll']));
        await controlled.close(WebSocketStatus.normalClosure, '对方停止共享');
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(state.accepted, false);
        expect(state.status, '对方停止共享');
      } finally {
        await controlled.close(WebSocketStatus.normalClosure, '对方停止共享');
        await controller.close();
        await server.close(force: true);
      }
    });
    await tester.pump();
  });
}
