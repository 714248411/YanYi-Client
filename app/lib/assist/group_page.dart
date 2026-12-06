import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:localsend_app/model/cross_file.dart';
import 'package:localsend_app/provider/network/send_provider.dart';
import 'package:localsend_isolates/model/device.dart';
import 'package:localsend_isolates/model/file_type.dart';
import 'package:refena_flutter/refena_flutter.dart';
import 'assist_page.dart';
import 'invitation.dart';

Future<void> sendAssistInvitation(BuildContext context, Device device, String link, {required bool screen, bool controlRemote = true}) async {
  final mode = '${controlRemote ? "" : "offer-"}${screen ? "screen" : "blind"}';
  final bytes = utf8.encode('言易远程协助/1 $mode $link');
  final tag = parseAssistInvite(link).pathSegments.last.substring(0, 8);
  var delivered = false;
  await context.ref
      .notifier(sendProvider)
      .startSession(
        target: device,
        background: true,
        files: [
          CrossFile(
            name: '消息-$tag.txt',
            fileType: FileType.other,
            size: bytes.length,
            bytes: bytes,
            path: null,
            asset: null,
            thumbnail: null,
            lastModified: null,
            lastAccessed: null,
          ),
        ],
        onDelivered: () => delivered = true,
      );
  if (!delivered) throw const FormatException('协助请求未送达');
}

void routeGroupInput(Iterable<AssistState?> sessions, String msg) {
  for (final s in sessions) {
    if (s == null || !s.accepted || !s.controlling) continue;
    if (!msg.startsWith('gesture ') && !s.nativeInput) continue;
    if (msg.startsWith('text ') && !s.unicodeText) continue;
    s.sendDirectInput(msg);
  }
}

class GroupAssistPage extends StatefulWidget {
  final List<Device> devices;
  final bool screen;
  const GroupAssistPage({super.key, required this.devices, required this.screen});
  @override
  State<GroupAssistPage> createState() => _GroupAssistState();
}

class _GroupAssistState extends State<GroupAssistPage> {
  late final keys = [for (final _ in widget.devices) GlobalKey<AssistState>()];
  int selected = 0;
  late bool group = widget.devices.length > 1;

  void releaseInputs() {
    for (final key in keys) {
      final s = key.currentState;
      s?.editor?.close();
      if (s != null && s.accepted && s.nativeInput) s.sendDirectInput('release-input');
    }
  }

  void send(String msg) {
    final targets = group ? keys : [keys[selected]];
    routeGroupInput(targets.map((key) => key.currentState), msg);
  }

  Future<void> invite(Device device, String link) => sendAssistInvitation(context, device, link, screen: widget.screen);

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('设备控制')),
    body: Column(
      children: [
        if (widget.devices.length > 1)
          SwitchListTile(
            title: Text(group ? '同步群控' : '单台控制'),
            subtitle: Text(group ? '输入发给所有已同意的设备' : '输入仅发给当前设备'),
            value: group,
            onChanged: (v) {
              releaseInputs();
              setState(() => group = v);
            },
          ),
        if (widget.devices.length > 1)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (var i = 0; i < widget.devices.length; i++)
                  Padding(
                    padding: const EdgeInsets.all(4),
                    child: ChoiceChip(
                      label: Text(widget.devices[i].alias),
                      selected: selected == i,
                      onSelected: (_) {
                        releaseInputs();
                        setState(() => selected = i);
                      },
                    ),
                  ),
              ],
            ),
          ),
        Expanded(
          child: IndexedStack(
            index: selected,
            children: [
              for (var i = 0; i < widget.devices.length; i++)
                AssistPage(
                  key: keys[i],
                  peerIp: widget.devices[i].ip,
                  peerPort: widget.devices[i].port,
                  shareScreen: widget.screen,
                  controlRemote: true,
                  routeInput: send,
                  sendRequest: (link) => invite(widget.devices[i], link),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}
