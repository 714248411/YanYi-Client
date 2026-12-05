import 'dart:async';

import 'package:flutter/material.dart';
import 'package:localsend_app/model/cross_file.dart';
import 'package:localsend_app/provider/network/nearby_devices_provider.dart';
import 'package:localsend_app/provider/network/send_provider.dart';
import 'package:localsend_isolates/model/device.dart';
import 'package:localsend_isolates/model/session_status.dart';
import 'package:refena_flutter/refena_flutter.dart';

class OfflineSendDialog extends StatefulWidget {
  final List<CrossFile> files;
  const OfflineSendDialog({required this.files, super.key});
  @override
  State<OfflineSendDialog> createState() => _OfflineSendDialogState();
}

class _OfflineSendDialogState extends State<OfflineSendDialog> {
  final completed = <String>{};
  final declined = <String>{};
  final active = <String, String>{};
  final retryAfter = <String, DateTime>{};
  late final Timer timer;
  late Ref container;
  bool stopping = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    container = context.ref;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) discover();
    });
    timer = Timer.periodic(const Duration(seconds: 6), (_) => discover());
  }

  void discover() {
    if (stopping) return;
    final ref = context.ref;
    ref.redux(nearbyDevicesProvider).dispatch(StartMulticastScan());
    for (final device in ref.read(nearbyDevicesProvider).devices.values.toList()) {
      final key = device.fingerprint;
      if (key.isEmpty || device.ip == null || completed.contains(key) || declined.contains(key) || active.containsKey(key)) continue;
      if (retryAfter[key]?.isAfter(DateTime.now()) == true) continue;
      final session = 'offline-broadcast-${DateTime.now().microsecondsSinceEpoch}-$key';
      active[key] = session;
      unawaited(deliver(ref, device, session));
    }
    setState(() {});
  }

  Future<void> deliver(Ref ref, Device device, String session) async {
    final sender = ref.notifier(sendProvider);
    final key = device.fingerprint;
    try {
      await sender.startSession(
        target: device,
        files: widget.files,
        background: true,
        queueSessionId: session,
        onDelivered: () => completed.add(key),
      );
      final status = ref.read(sendProvider)[session]?.status;
      if (status == SessionStatus.declined || status == SessionStatus.canceledByReceiver || status == SessionStatus.tooManyAttempts) {
        declined.add(key);
      }
    } catch (e) {
      debugPrint('Offline broadcast transfer failed: $e');
    } finally {
      if (ref.read(sendProvider).containsKey(session)) sender.closeSession(session);
      active.remove(key);
      retryAfter[key] = DateTime.now().add(const Duration(seconds: 30));
      if (mounted && !stopping) setState(() {});
    }
  }

  @override
  void dispose() {
    stop();
    super.dispose();
  }

  void stop() {
    if (stopping) return;
    stopping = true;
    timer.cancel();
    for (final session in active.values.toList()) {
      container.notifier(sendProvider).cancelSession(session);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('离线发送'),
    content: Text(
      '保持此窗口打开，新上线的设备也会收到接收邀请。\n\n本次发送 ${widget.files.length} 项 · 已送达 ${completed.length} 台\n正在联系 ${active.length} 台 · 已拒绝或受限 ${declined.length} 台',
    ),
    actions: [
      TextButton(
        onPressed: () {
          stop();
          Navigator.pop(context);
        },
        child: const Text('停止发送'),
      ),
    ],
  );
}
