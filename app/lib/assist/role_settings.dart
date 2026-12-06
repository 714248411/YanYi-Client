import 'package:localsend_app/assist/connection_page.dart';
import 'package:localsend_app/web_helper/mailbox.dart';
import 'package:localsend_app/provider/network/nearby_devices_provider.dart';
import 'package:refena_flutter/refena_flutter.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

const assistRoleKey = 'yanyi.assist.role';
Future<String?> assistRole() async => (await SharedPreferences.getInstance()).getString(assistRoleKey);

class AssistRoleSettings extends StatefulWidget {
  const AssistRoleSettings({super.key});
  @override
  State<AssistRoleSettings> createState() => _RoleSettingsState();
}

class _RoleSettingsState extends State<AssistRoleSettings> {
  String? role;
  bool ready = false;
  bool starting = false;

  @override
  void initState() {
    super.initState();
    assistRole().then((v) {
      if (mounted)
        setState(() {
          role = v;
          ready = true;
        });
    });
  }

  Future<void> choose(String value) async {
    setState(() => ready = false);
    try {
      final saved = await (await SharedPreferences.getInstance()).setString(assistRoleKey, value);
      if (!saved) throw StateError('设置保存失败');
      if (mounted) setState(() => role = value);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => ready = true);
    }
  }

  Future<void> run() async {
    if (starting) return;
    setState(() => starting = true);
    try {
      await startRole();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('启动失败，请重试：$e')));
    } finally {
      if (mounted) setState(() => starting = false);
    }
  }

  Future<void> startRole() async {
    await startMail();
    if (!mounted) return;
    context.ref.redux(nearbyDevicesProvider).dispatch(StartMulticastScan());
    await openAssistConnection(context, controlRemote: role != 'host');
  }

  @override
  Widget build(BuildContext context) => Card(
    child: Column(
      children: [
        const ListTile(title: Text('远程协助角色')),
        CheckboxListTile(
          title: const Text('控制端'),
          subtitle: const Text('操作其他设备'),
          value: role == 'controller',
          onChanged: ready && !starting ? (_) => choose('controller') : null,
        ),
        CheckboxListTile(
          title: const Text('被控制端'),
          subtitle: const Text('选择设备，邀请对方控制本机'),
          value: role == 'host',
          onChanged: ready && !starting ? (_) => choose('host') : null,
        ),
        Padding(
          padding: const EdgeInsets.all(12),
          child: FilledButton(
            onPressed: ready && role != null && !starting ? run : null,
            child: Text(
              starting
                  ? '正在运行'
                  : role == 'controller'
                  ? '选择设备'
                  : role == 'host'
                  ? '选择设备'
                  : '请先选择角色',
            ),
          ),
        ),
      ],
    ),
  );
}
