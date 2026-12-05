import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:localsend_app/provider/security_provider.dart';
import 'package:refena_flutter/refena_flutter.dart';
import 'host.dart';
import 'gkme_editor.dart';
import 'invitation.dart';

class AssistPage extends StatefulWidget {
  final String? peerIp, requestInvite;
  final int? peerPort;
  final Future<void> Function(String)? sendRequest;
  final bool shareScreen;
  const AssistPage({super.key, this.peerIp, this.peerPort, this.requestInvite, this.sendRequest, this.shareScreen = true});
  @override
  State<AssistPage> createState() => _AssistState();
}

class _AssistState extends State<AssistPage> {
  final code = TextEditingController();
  bool screen = true, working = false, controlling = false, accepted = false;
  String status = '', token = '', fingerprint = '', address = '';
  List<String> addresses = [];
  HttpServer? server;
  HttpClient? client;
  WebSocket? peer;
  AttendedHost? host;
  Timer? expiry, poll;
  Uint8List? image;
  Offset? start;
  int epoch = 0;
  int quarterTurns = 0;
  bool choosing = false, split = false;
  bool? splitChoice, rotateChoice;

  void applyChoices() {
    if (splitChoice == null || rotateChoice == null) {
      refresh();
      return;
    }
    split = splitChoice!;
    quarterTurns = rotateChoice! ? 1 : 0;
    choosing = false;
    refresh();
    openEditor();
  }

  GkmeEditor? editor;
  bool nativeInput = false;
  Future<void> openEditor() async {
    editor?.close();
    final next = GkmeEditor();
    editor = next;
    try {
      final currentPeer = peer;
      await next.open(
        (msg) {
          if (accepted && controlling && identical(currentPeer, peer)) peer?.add(msg);
        },
        () => accepted && controlling && screen ? image : null,
        nativeInput,
        live: accepted && controlling,
        presentation: accepted && controlling ? {'split': split, 'screen': screen, 'turns': quarterTurns} : null,
      );
    } catch (_) {
      next.close();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('无法打开 GKME 编辑器，请检查本机编辑窗口和运行环境。')));
    }
  }

  @override
  void initState() {
    super.initState();
    screen = widget.shareScreen;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.sendRequest != null) {
        offer();
      } else if (widget.requestInvite != null) {
        code.text = widget.requestInvite!;
        join();
      }
    });
  }

  bool frameBusy = false;
  int pendingInputs = 0;
  DateTime lastSeen = DateTime.now();

  void refresh() {
    if (mounted) setState(() {});
  }

  void end([String reason = '协助已结束']) {
    editor?.close();
    epoch++;
    expiry?.cancel();
    poll?.cancel();
    final old = peer;
    peer = null;
    old?.close();
    server?.close(force: true);
    server = null;
    client?.close(force: true);
    client = null;
    host?.close();
    host = null;
    image = null;
    start = null;
    quarterTurns = 0;
    choosing = false;
    split = false;
    splitChoice = rotateChoice = null;
    nativeInput = false;
    accepted = false;
    controlling = false;
    working = false;
    frameBusy = false;
    pendingInputs = 0;
    token = '';
    status = reason;
    refresh();
  }

  @override
  void dispose() {
    editor?.close();
    epoch++;
    expiry?.cancel();
    poll?.cancel();
    peer?.close();
    server?.close(force: true);
    client?.close(force: true);
    host?.close();
    code.dispose();
    super.dispose();
  }

  String get invite => 'yanyi-assist://$address:${server!.port}/$fingerprint/$token';

  Future<void> offer() async {
    final id = ++epoch;
    final key = context.read(securityProvider);
    working = true;
    status = '';
    refresh();
    try {
      if (widget.sendRequest == null && Platform.isAndroid && AttendedHost.android('status') != 'ready') {
        throw const FormatException('请在系统设置 → 无障碍中开启「言易远程协助」，然后返回。');
      }
      final interfaces = await NetworkInterface.list(type: InternetAddressType.IPv4);
      if (!mounted || epoch != id) return;
      addresses = interfaces.expand((i) => i.addresses).map((a) => a.address).toSet().toList();
      if (addresses.isEmpty) throw const FormatException('请先连接局域网。');
      address = addresses.first;
      if (widget.peerIp != null) {
        final socket = await Socket.connect(widget.peerIp!, widget.peerPort!, timeout: const Duration(seconds: 4));
        address = socket.address.address;
        socket.destroy();
        if (!mounted || epoch != id) return;
      }
      final tls = SecurityContext()
        ..useCertificateChainBytes(utf8.encode(key.certificate))
        ..usePrivateKeyBytes(utf8.encode(key.privateKey));
      final bound = await HttpServer.bindSecure(InternetAddress.anyIPv4, 0, tls);
      if (!mounted || epoch != id) {
        await bound.close(force: true);
        return;
      }
      server = bound;
      fingerprint = certificatePin(key.certificate);
      final random = Random.secure();
      token = base64UrlEncode(List.generate(24, (_) => random.nextInt(256)));
      bound.listen(
        (r) => incoming(r, id),
        onError: (Object _) {
          if (epoch == id) end('网络连接中断');
        },
      );
      expiry = Timer(const Duration(minutes: 2), () => end('邀请已过期'));
      working = false;
      status = '邀请有效期 2 分钟，等待对方连接';
      refresh();
      if (widget.sendRequest != null) await widget.sendRequest!(invite);
    } catch (e) {
      if (epoch == id && mounted) end(e is FormatException ? e.message : '无法建立协助，请检查网络与系统权限');
    }
  }

  Future<void> incoming(HttpRequest r, int id) async {
    if (epoch != id ||
        token.isEmpty ||
        r.uri.path != '/$token' ||
        (widget.peerIp != null && r.connectionInfo?.remoteAddress.address != widget.peerIp) ||
        !WebSocketTransformer.isUpgradeRequest(r)) {
      r.response.statusCode = HttpStatus.notFound;
      await r.response.close();
      return;
    }
    token = '';
    final remote = r.connectionInfo?.remoteAddress.address ?? '';
    final channel = await WebSocketTransformer.upgrade(r);
    if (!mounted || id != epoch) {
      await channel.close();
      return;
    }
    peer = channel;
    channel.pingInterval = const Duration(seconds: 5);
    if (widget.sendRequest != null) {
      expiry?.cancel();
      watchRemote(channel, id);
      return;
    }
    channel.listen(
      (msg) => hostMessage(msg, id),
      onError: (Object _) {
        if (epoch == id) end();
      },
      onDone: () {
        if (epoch == id) end();
      },
    );
    status = '设备 $remote 请求${screen ? "看屏并操作" : "仅操作（不传屏）"}';
    refresh();
  }

  Future<void> approve() async {
    final id = epoch;
    if (accepted || working || peer == null) return;
    working = true;
    refresh();
    try {
      final native = AttendedHost();
      host = native;
      await native.start(screen);
      if (epoch != id || !mounted) return;
      accepted = true;
      working = false;
      lastSeen = DateTime.now();
      expiry?.cancel();
      expiry = Timer.periodic(const Duration(seconds: 2), (_) {
        if (DateTime.now().difference(lastSeen).inSeconds > 10) end('对方已断开');
      });
      peer!.add(screen ? 'screen' : 'blind');
      status = screen ? '对方正在查看屏幕并操作' : '对方正在操作，屏幕画面未共享';
      refresh();
    } catch (e) {
      if (epoch == id) end('启动失败：$e');
    }
  }

  Future<void> hostMessage(dynamic msg, int id) async {
    if (!accepted || epoch != id || msg is! String || msg.length > 80) return;
    lastSeen = DateTime.now();
    try {
      if (msg == 'input-caps') {
        if (Platform.isWindows) peer?.add('windows-input');
      } else if (Platform.isWindows && validNativeInput(msg)) {
        await dispatchInput(msg, id);
      } else if (msg == 'poll' && !frameBusy) {
        frameBusy = true;
        final data = await host!.command(screen ? 'frame' : 'ping');
        if (epoch != id) return;
        if (data == 'ended' || data == 'disabled') {
          end();
          return;
        }
        if (screen && data.isNotEmpty && data != 'ok') {
          peer?.add(base64Decode(data));
        } else {
          peer?.add('tick');
        }
        frameBusy = false;
      } else if (RegExp(r'^gesture(?: (?:10000|[0-9]{1,4})){4}$').hasMatch(msg)) {
        await dispatchInput(msg, id);
      }
    } catch (_) {
      if (epoch == id) end();
    }
  }

  Future<void> dispatchInput(String msg, int id) async {
    if (pendingInputs >= 64) {
      end('输入超过当前连接的处理速度');
      return;
    }
    pendingInputs++;
    try {
      final result = await host!.command(msg);
      if (epoch == id && result != 'ok') end();
    } finally {
      if (epoch == id) pendingInputs--;
    }
  }

  Future<void> join() async {
    final id = ++epoch;
    working = true;
    status = '正在连接';
    refresh();
    try {
      final u = parseAssistInvite(code.text);
      final ws = await connectInvite(u, id);
      if (!mounted || epoch != id) {
        await ws.close();
        return;
      }
      if (widget.requestInvite != null) {
        peer = ws;
        working = false;
        ws.pingInterval = const Duration(seconds: 5);
        ws.listen(
          (msg) => hostMessage(msg, id),
          onError: (Object _) {
            if (epoch == id) end();
          },
          onDone: () {
            if (epoch == id) end();
          },
        );
        await approve();
        return;
      }
      watchRemote(ws, id);
    } catch (e) {
      if (epoch == id && mounted) end(assistConnectionError(e));
    }
  }

  Future<WebSocket> connectInvite(Uri invite, int id) async {
    final chatIp = widget.peerIp;
    final addresses = {
      if (chatIp != null && InternetAddress.tryParse(chatIp)?.type == InternetAddressType.IPv4) chatIp,
      invite.host,
    };
    for (final address in addresses) {
      if (!mounted || epoch != id) throw StateError('会话已结束');
      final route = invite.replace(host: address);
      final http = assistClient(route);
      client = http;
      try {
        return await WebSocket.connect(
          Uri(scheme: 'wss', host: address, port: route.port, path: '/${route.pathSegments.last}').toString(),
          customClient: http,
        ).timeout(const Duration(seconds: 10));
      } catch (error) {
        http.close(force: true);
        if (address == addresses.last || error is WebSocketException) rethrow;
      }
    }
    throw StateError('没有可用地址');
  }

  void watchRemote(WebSocket ws, int id) {
    peer = ws;
    controlling = true;
    working = false;
    status = '等待对方同意';
    code.clear();
    refresh();
    ws.pingInterval = const Duration(seconds: 5);
    ws.listen(
      (msg) {
        if (epoch != id) return;
        if (!accepted && (msg == 'screen' || msg == 'blind')) {
          screen = msg == 'screen';
          accepted = true;
          choosing = screen;
          status = screen ? '看屏并操作' : '仅操作 · 不接收屏幕画面';
          refresh();
          ws.add('poll');
          ws.add('input-caps');
          if (!screen) openEditor();
          return;
        }
        if (!accepted) return;
        if (msg == 'windows-input') {
          nativeInput = true;
          editor?.enableNativeInput();
          return;
        }
        if (screen && msg is List<int> && msg.length <= 3000000) {
          image = Uint8List.fromList(msg);
          refresh();
        } else if (msg != 'tick') {
          end('会话数据异常');
          return;
        }
        poll?.cancel();
        poll = Timer(const Duration(milliseconds: 650), () {
          if (epoch == id) ws.add('poll');
        });
      },
      onDone: () {
        if (epoch == id) end();
      },
      onError: (Object _) {
        if (epoch == id) end('连接已断开');
      },
    );
  }

  Widget pointerSurface(Widget child) => Builder(
    builder: (ctx) {
      Offset position(PointerEvent event) {
        final size = (ctx.findRenderObject()! as RenderBox).size;
        return Offset((event.localPosition.dx / size.width).clamp(0, 1).toDouble(), (event.localPosition.dy / size.height).clamp(0, 1).toDouble());
      }

      return Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (e) => start = position(e),
        onPointerCancel: (_) => start = null,
        onPointerUp: (e) {
          final from = start;
          start = null;
          if (from == null) return;
          final to = position(e);
          peer?.add('gesture ${[from.dx, from.dy, to.dx, to.dy].map((v) => (v * 10000).round()).join(" ")}');
        },
        child: child,
      );
    },
  );

  Widget optionRow(String title, String yes, String no, bool? value, ValueChanged<bool> select) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Text(title),
        const SizedBox(width: 12),
        Expanded(
          child: Wrap(
            alignment: WrapAlignment.end,
            spacing: 6,
            children: [
              ChoiceChip(label: Text(yes), selected: value == true, onSelected: (_) => select(true)),
              ChoiceChip(label: Text(no), selected: value == false, onSelected: (_) => select(false)),
            ],
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final active = server != null || peer != null || working;
    if (choosing) {
      return Scaffold(
        body: Stack(
          children: [
            const ModalBarrier(dismissible: false, color: Colors.black54),
            AlertDialog(
              title: const Text('协助设置'),
              scrollable: true,
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const ListTile(title: Text('连接方式'), trailing: Text('局域网直连')),
                  optionRow('显示方式', '分屏', '不分屏', splitChoice, (v) {
                    splitChoice = v;
                    applyChoices();
                  }),
                  optionRow('画面方向', '旋转 90°', '不旋转', rotateChoice, (v) {
                    rotateChoice = v;
                    applyChoices();
                  }),
                ],
              ),
              actions: [
                TextButton(onPressed: () => end(), child: const Text('取消')),
              ],
            ),
          ],
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('远程协助'),
        actions: [
          if ((controlling && accepted) || !active) TextButton(onPressed: openEditor, child: const Text('GKME 编辑器')),
          if (controlling && accepted && screen)
            IconButton(
              tooltip: '画面顺时针旋转 90°',
              icon: const Icon(Icons.rotate_right),
              onPressed: () => setState(() {
                start = null;
                quarterTurns = (quarterTurns + 1) % 4;
              }),
            ),
          if (active) TextButton(onPressed: () => end(), child: const Text('结束')),
        ],
      ),
      body: controlling && accepted
          ? Column(
              children: [
                Text(status),
                Expanded(
                  child: Center(
                    child: screen
                        ? (image == null
                              ? const CircularProgressIndicator()
                              : RotatedBox(
                                  quarterTurns: quarterTurns,
                                  child: FittedBox(fit: BoxFit.contain, child: pointerSurface(Image.memory(image!, gaplessPlayback: true))),
                                ))
                        : pointerSurface(
                            Container(
                              color: Theme.of(context).colorScheme.surfaceContainerHighest,
                              alignment: Alignment.center,
                              child: const Text('触控区 · 点按或拖动对应屏幕位置'),
                            ),
                          ),
                  ),
                ),
              ],
            )
          : ListView(
              padding: const EdgeInsets.all(20),
              children: [
                if (status.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 16), child: Text(status)),
                if (!active && widget.sendRequest == null && widget.requestInvite == null) ...[
                  const Text('接受协助'),
                  Wrap(
                    spacing: 8,
                    children: [
                      ChoiceChip(label: const Text('看屏并操作'), selected: screen, onSelected: (_) => setState(() => screen = true)),
                      ChoiceChip(label: const Text('仅操作，不传屏'), selected: !screen, onSelected: (_) => setState(() => screen = false)),
                    ],
                  ),
                  FilledButton(onPressed: offer, child: const Text('生成一次性邀请')),
                  const Divider(height: 36),
                  TextField(
                    controller: code,
                    decoration: const InputDecoration(labelText: '对方的协助邀请'),
                  ),
                  OutlinedButton(onPressed: join, child: const Text('请求协助对方')),
                ],
                if (token.isNotEmpty && server != null && widget.sendRequest == null) ...[
                  if (addresses.length > 1)
                    DropdownButton<String>(
                      value: address,
                      items: addresses.map((a) => DropdownMenuItem(value: a, child: Text(a))).toList(),
                      onChanged: (a) {
                        if (a != null) setState(() => address = a);
                      },
                    ),
                  SelectableText(invite),
                  OutlinedButton(
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: invite));
                    },
                    child: const Text('复制邀请，发给对方'),
                  ),
                ],
                if (peer != null && !controlling && !accepted && !working) ...[
                  FilledButton(onPressed: approve, child: Text(screen ? '同意共享屏幕和操作' : '同意操作，不共享屏幕')),
                  OutlinedButton(onPressed: () => end('已拒绝'), child: const Text('拒绝')),
                ],
              ],
            ),
    );
  }
}
