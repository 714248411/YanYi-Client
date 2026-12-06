import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:localsend_app/pages/home_page.dart';
import 'package:localsend_app/pages/home_page_controller.dart';
import 'package:refena_flutter/refena_flutter.dart';

class NativeGamepadButton extends StatefulWidget {
  const NativeGamepadButton({super.key});

  @override
  State<NativeGamepadButton> createState() => _NativeGamepadButtonState();
}

class _NativeGamepadButtonState extends State<NativeGamepadButton> {
  bool busy = false;

  Future<void> open() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      if (Platform.isAndroid) {
        await const MethodChannel('org.localsend.localsend_app/localsend').invokeMethod<void>('openGamepad2');
      } else {
        final helper = File(Platform.resolvedExecutable).parent.uri.resolve('GkmeEditor.exe').toFilePath();
        final result = await Process.run(helper, ['--native-gamepad', '$pid']);
        if (result.exitCode != 0) throw StateError('无法启动随包的手柄主机（${result.exitCode}）');
      }
      if (!mounted) return;
      final home = context.ref.redux(homePageControllerProvider);
      Navigator.of(context).popUntil((route) => route.isFirst);
      home.dispatch(ChangeTabAction(HomeTab.send));
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('无法打开手柄模式2，$error')));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => TextButton.icon(
    onPressed: busy ? null : open,
    icon: const Icon(Icons.sports_esports_outlined),
    label: const Text('手柄模式2'),
  );
}
