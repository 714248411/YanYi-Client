import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';
import 'package:jni/jni.dart' as jni;

class GkmeEditor {
  HttpServer? _server;
  WebSocket? _input;
  Process? _window;
  bool _closed = false;
  bool _nativeInput = false;

  void enableNativeInput() {
    _nativeInput = true;
    _input?.add('windows-input');
  }

  Future<void> open(
    void Function(String) send,
    Uint8List? Function() frame,
    bool nativeInput, {
    required bool live,
    Map<String, Object>? presentation,
    String? windowsExecutable,
  }) async {
    _nativeInput = nativeInput;
    final random = Random.secure();
    final token = base64UrlEncode(List.generate(24, (_) => random.nextInt(256)));
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 39276);
    if (_closed) {
      await server.close(force: true);
      return;
    }
    _server = server;
    final origin = 'http://127.0.0.1:${server.port}';
    final assets = (await AssetManifest.loadFromAssetBundle(rootBundle)).listAssets().toSet();
    if (_closed) return;
    server.listen((request) async {
      final parts = request.uri.pathSegments;
      final res = request.response;
      try {
        if (_closed ||
            request.headers.value('host') != '127.0.0.1:${server.port}' ||
            request.method != 'GET' ||
            parts.length < 2 ||
            parts.first != token) {
          res.statusCode = 404;
        } else {
          final requested = parts.skip(1).join('/');
          final path = presentation == null
              ? requested
              : switch (requested) {
                  'index.html' => 'assist-view.html',
                  'gamepad.html' => 'index.html',
                  _ => requested,
                };
          if (path == 'input' && request.headers.value('origin') == origin && WebSocketTransformer.isUpgradeRequest(request)) {
            final ws = await WebSocketTransformer.upgrade(request);
            if (_closed) {
              await ws.close();
              return;
            }
            _input?.close();
            _input = ws;
            ws.add(live ? 'assist-live' : 'assist-edit');
            if (_nativeInput) ws.add('windows-input');
            ws.listen(
              (msg) {
                if (_closed || !identical(ws, _input) || msg is! String || msg.length > 48) return;
                if (_nativeInput && validNativeInput(msg)) {
                  send(msg);
                  return;
                }
                if (live && presentation?['screen'] == true && RegExp(r'^gesture(?: (?:10000|[0-9]{1,4})){4}$').hasMatch(msg)) {
                  send(msg);
                  return;
                }
                final m = RegExp(r'^tap (10000|[0-9]{1,4}) (10000|[0-9]{1,4})$').firstMatch(msg);
                if (m != null) send('gesture ${m[1]} ${m[2]} ${m[1]} ${m[2]}');
              },
              onError: (Object _) {},
              onDone: () {
                if (_nativeInput && identical(ws, _input)) send('release-input');
              },
            );
            return;
          }
          res.headers.set('Cache-Control', 'no-store');
          res.headers.set('Referrer-Policy', 'no-referrer');
          res.headers.set('X-Frame-Options', requested == 'gamepad.html' && presentation != null ? 'SAMEORIGIN' : 'DENY');
          if (path == 'view-options' && presentation != null) {
            res.headers.contentType = ContentType.json;
            res.write(jsonEncode(presentation));
          } else if (path == 'frame') {
            final data = frame();
            if (data == null) {
              res.statusCode = 404;
            } else {
              res.headers.contentType = ContentType('image', 'jpeg');
              res.add(data);
            }
          } else if (assets.contains('assets/gkme/$path')) {
            final type =
                {
                  'js': 'application/javascript',
                  'html': 'text/html',
                  'css': 'text/css',
                  'png': 'image/png',
                  'ico': 'image/x-icon',
                  'webmanifest': 'application/manifest+json',
                }[path.split('.').last] ??
                'text/plain';
            res.headers.set('Content-Type', type);
            final data = await rootBundle.load('assets/gkme/$path');
            res.add(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
          } else {
            res.statusCode = 404;
          }
        }
        await res.close();
      } catch (_) {
        try {
          await res.close();
        } catch (_) {}
      }
    });
    final url = '$origin/$token/index.html';
    if (Platform.isAndroid) {
      final cls = jni.JClass.forName('org/localsend/localsend_app/FastTransferApplication');
      final arg = url.toJString();
      try {
        cls.staticMethodId('openGkmeEditor', '(Ljava/lang/String;)V').call(cls, jni.jvoid.type, [arg]);
      } finally {
        arg.release();
        cls.release();
      }
    } else {
      final exe = windowsExecutable ?? File(Platform.resolvedExecutable).parent.uri.resolve('GkmeEditor.exe').toFilePath();
      final window = await Process.start(exe, [url]);
      if (_closed) {
        window.kill();
        return;
      }
      _window = window;
      final result = await window.exitCode;
      if (!_closed) {
        close();
        if (Platform.isWindows && windowsExecutable == null) {
          if (await windowManager.isMinimized()) await windowManager.restore();
          await windowManager.show();
          await windowManager.focus();
        }
        if (result != 0) throw StateError('WebView2');
      }
    }
  }

  void close() {
    _closed = true;
    _input?.close();
    _server?.close(force: true);
    _window?.kill();
  }
}

bool validNativeInput(String value) {
  if (value == 'release-input') return true;
  return RegExp(r'^(?:key [0-9]{1,3} [01]|mb [0-4] [01]|move(?: -?[0-9]{1,4}){4})$').hasMatch(value);
}
