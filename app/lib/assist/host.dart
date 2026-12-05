import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:jni/jni.dart' as jni;

class AttendedHost {
  Process? _process;
  StreamIterator<String>? _lines;
  Future<void> _pending = Future.value();
  bool _closed = false;

  static String android(String value) {
    final cls = jni.JClass.forName('org/localsend/localsend_app/AttendedInput');
    final arg = value.toJString();
    try {
      final result = cls.staticMethodId('command', '(Ljava/lang/String;)Ljava/lang/String;').call(cls, jni.JString.type, [arg]);
      return result.toDartString(releaseOriginal: true);
    } finally {
      arg.release();
      cls.release();
    }
  }

  Future<void> start(bool screen) async {
    final mode = screen ? 'screen' : 'blind';
    if (Platform.isAndroid) {
      final response = android(mode);
      if (response != 'ok') throw StateError(response == 'requiresAndroid11' ? '手机共享画面需要 Android 11 或以上版本' : '请在系统无障碍设置中启用「言易远程协助」');
      for (var i = 0; i < 1200 && !_closed; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        if (_closed) break;
        final status = android('status');
        if (status == 'active') return;
        if (i >= 20 && status != 'awaitingConsent') break;
      }
      throw StateError('共享未启动，请解锁设备并确认系统录屏授权。');
    }
    final executable = File(Platform.resolvedExecutable).parent.uri.resolve('AttendedHost.exe').toFilePath();
    final process = await Process.start(executable, [mode]);
    if (_closed) {
      process.kill();
      throw StateError('会话已结束');
    }
    _process = process;
    _lines = StreamIterator(process.stdout.transform(utf8.decoder).transform(const LineSplitter()));
    if (!await _lines!.moveNext().timeout(const Duration(seconds: 8)) || _lines!.current != 'ready') throw StateError('未能启动远程协助');
  }

  Future<String> command(String cmd) {
    final next = _pending.then((_) => _command(cmd));
    _pending = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }

  Future<String> _command(String cmd) async {
    if (_closed) throw StateError('会话已结束');
    if (Platform.isAndroid) return android(cmd);
    _process!.stdin.writeln(cmd);
    await _process!.stdin.flush();
    if (!await _lines!.moveNext().timeout(const Duration(seconds: 5))) throw StateError('协助已结束');
    return _lines!.current;
  }

  void close() {
    if (_closed) return;
    _closed = true;
    if (Platform.isAndroid) {
      android('end');
    }
    final child = _process;
    if (child != null) {
      unawaited(child.stdin.close().catchError((Object _) {}));
      unawaited(
        child.exitCode.timeout(
          const Duration(seconds: 2),
          onTimeout: () {
            child.kill();
            return -1;
          },
        ),
      );
    }
  }
}
