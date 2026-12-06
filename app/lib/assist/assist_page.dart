import 'dart:async';
import 'dart:convert';
import 'dart:collection';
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
import 'role_settings.dart' show assistRole;
import 'preview_pacer.dart';

class AssistPage extends StatefulWidget {
  final String? peerIp, requestInvite;
  final int? peerPort;
  final Future<void> Function(String)? sendRequest;
  final bool shareScreen;
  final bool? controlRemote;
  final ValueChanged<String>? routeInput;
  const AssistPage({
    super.key,
    this.peerIp,
    this.peerPort,
    this.requestInvite,
    this.sendRequest,
    this.shareScreen = true,
    this.routeInput,
    this.controlRemote,
  });
  @override
  State<AssistPage> createState() => AssistState();
}

class AssistState extends State<AssistPage> {
  void sendInput(String msg) {
    if (!accepted || !controlling || peer == null) return;
    if (widget.routeInput != null)
      widget.routeInput!(msg);
    else
      sendDirectInput(msg);
  }

  void sendDirectInput(String msg) {
    if (!accepted || !controlling || peer == null) return;
    if (adaptivePreview) {
      if (inputTimes.length >= 64) {
        end('输入超过当前连接的处理速度');
        return;
      }
      inputTimes.add(clock.elapsedMilliseconds);
    }
    peer!.add(msg);
  }

  PreviewPacer preview = PreviewPacer();
  final clock = Stopwatch()..start();
  final inputTimes = Queue<int>();
  bool adaptivePreview = false, frameRequested = false;
  bool previewVisible = true;
  int requestedAt = 0, frameRevision = 0;
  int receivedFrameBytes = 0;
  int? inputAckMs, lastAckAt;
  String sentPreview = '';
  bool avcCapable = false, avcWanted = false, avcStarted = false, avcFailed = false;
  int lastVideoAt = 0, videoAwaitingCredit = 0;
  String encoderName = '';
  (int, int)? videoSize;

  void syncVideo() {
    if (!controlling) return;
    final wanted = accepted && controlling && screen && avcWanted && avcCapable && !avcFailed;
    if (wanted == avcStarted) return;
    avcStarted = wanted;
    if (wanted) {
      lastVideoAt = clock.elapsedMilliseconds;
      peer?.add('avc-start');
    } else {
      peer?.add('avc-stop');
      editor?.stopVideo();
      videoSize = null;
    }
  }

  void videoFailed() {
    avcFailed = true;
    syncVideo();
  }

  bool receiveVideo(Uint8List data) {
    if (data.length < 10 || data[0] != 89 || data[1] != 65 || data[2] != 86 || data[3] != 49) return false;
    if (!avcStarted) return true; // A final in-flight frame after the viewer closed.
    final width = data[4] * 256 + data[5], height = data[6] * 256 + data[7], label = data[8];
    if (width < 2 || height < 2 || width > 1920 || height > 1920 || data.length <= 9 + label || editor?.feedVideo(data) != true) {
      videoFailed();
      return true;
    }
    encoderName = utf8.decode(Uint8List.sublistView(data, 9, 9 + label), allowMalformed: true);
    videoSize = (width, height);
    final now = clock.elapsedMilliseconds;
    preview.observeVideoInterval(now - lastVideoAt, now);
    lastVideoAt = now;
    receivedFrameBytes += data.length;
    frameRevision++;
    editor?.frameAvailable();
    peer?.add('avc-credit');
    return true;
  }

  void selectFrameRate(int value) {
    if (![0, 30, 60].contains(value)) return;
    preview.mode = value;
    updatePreview();
    refresh();
  }

  void updatePreview() {
    if (!accepted || !controlling || !adaptivePreview || !screen) return;
    if (sentPreview != preview.command) {
      sentPreview = preview.command;
      peer?.add(sentPreview);
    }
  }

  void requestFrame(int id) {
    if (epoch != id || !accepted || !controlling || frameRequested) return;
    if (avcStarted) {
      if (inputTimes.isNotEmpty && clock.elapsedMilliseconds - inputTimes.first > 5000) {
        end('按键处理超时，协助已停止');
        return;
      }
      updatePreview();
      if (clock.elapsedMilliseconds - lastVideoAt > 5000) {
        videoFailed();
      } else {
        peer?.add('heartbeat');
        poll = Timer(const Duration(milliseconds: 300), () => requestFrame(id));
        return;
      }
    }
    // Keep input ahead of video; never queue frames behind pending input.
    if (adaptivePreview && (!previewVisible || inputTimes.isNotEmpty)) {
      if (inputTimes.isNotEmpty && clock.elapsedMilliseconds - inputTimes.first > 5000) {
        end('按键处理超时，协助已停止');
        return;
      }
      peer?.add('heartbeat');
      poll = Timer(Duration(milliseconds: previewVisible ? 50 : 500), () => requestFrame(id));
      return;
    }
    updatePreview();
    frameRequested = true;
    requestedAt = clock.elapsedMilliseconds;
    peer?.add('poll');
  }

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
  bool nativeInput = false, unicodeText = false;
  Future<void> openEditor() async {
    avcWanted = false;
    syncVideo();
    avcFailed = false;
    editor?.close();
    final next = GkmeEditor();
    editor = next;
    try {
      final currentPeer = peer;
      await next.open(
        (msg) {
          if (accepted && controlling && identical(currentPeer, peer) && (!msg.startsWith('text ') || unicodeText)) sendInput(msg);
        },
        () => accepted && controlling && screen ? image : null,
        nativeInput,
        live: accepted && controlling,
        presentation: accepted && controlling
            ? {
                'split': split,
                'screen': screen,
                'turns': quarterTurns,
                'fps': preview.mode,
                'preference': preview.preference,
                'mobile': Platform.isAndroid,
              }
            : null,
        previewMode: selectFrameRate,
        previewPreference: (value) {
          preview.preference = value;
          updatePreview();
        },
        previewStats: () => {
          'timeMs': clock.elapsedMilliseconds,
          'frames': frameRevision,
          'bytes': receivedFrameBytes,
          'inputAckMs': lastAckAt != null && clock.elapsedMilliseconds - lastAckAt! < 5000 ? inputAckMs : null,
          'adaptive': adaptivePreview,
          'unicodeText': unicodeText,
          'encoder': videoSize == null ? null : encoderName,
          'avcFailed': avcFailed,
          'preference': preview.preference,
        },
        previewVisibility: (visible) => previewVisible = visible,
        frameRevision: () => frameRevision,
        videoSize: () => videoSize,
        videoError: () {
          if (identical(editor, next) && identical(peer, currentPeer)) videoFailed();
        },
        videoDemand: (wanted) {
          if (identical(editor, next) && identical(peer, currentPeer)) {
            avcWanted = wanted;
            syncVideo();
          }
        },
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
    editor?.disconnect(reason);
    epoch++;
    expiry?.cancel();
    poll?.cancel();
    final old = peer;
    peer = null;
    old?.close(WebSocketStatus.normalClosure, reason.length <= 40 ? reason : '协助服务发生错误');
    server?.close(force: true);
    server = null;
    client?.close(force: true);
    client = null;
    host?.close();
    host = null;
    avcCapable = avcWanted = avcStarted = avcFailed = false;
    videoSize = null;
    encoderName = '';
    videoAwaitingCredit = 0;
    image = null;
    start = null;
    quarterTurns = 0;
    choosing = false;
    split = false;
    splitChoice = rotateChoice = null;
    nativeInput = false;
    unicodeText = false;
    accepted = false;
    controlling = false;
    working = false;
    frameBusy = false;
    pendingInputs = 0;
    inputTimes.clear();
    receivedFrameBytes = frameRevision = 0;
    inputAckMs = lastAckAt = null;
    adaptivePreview = frameRequested = false;
    previewVisible = true;
    sentPreview = '';
    preview = PreviewPacer();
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
      final role = await assistRole();
      if (!mounted || epoch != id) return;
      final controlsRemote = widget.controlRemote ?? widget.sendRequest != null;
      if (widget.controlRemote == null && role == 'host' && controlsRemote) throw const FormatException('请在设置中选择控制端');
      if (widget.controlRemote == null && role == 'controller' && !controlsRemote) throw const FormatException('请在设置中选择被控制端');
      if (!controlsRemote && Platform.isAndroid && AttendedHost.android('status') != 'ready') {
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
    final channel = await WebSocketTransformer.upgrade(r, compression: CompressionOptions.compressionOff);
    if (!mounted || id != epoch) {
      await channel.close();
      return;
    }
    peer = channel;
    channel.pingInterval = const Duration(seconds: 5);
    if (widget.controlRemote ?? widget.sendRequest != null) {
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
    if (widget.sendRequest != null && widget.controlRemote == false) await approve();
  }

  Future<void> approve() async {
    final id = epoch;
    if (accepted || working || peer == null) return;
    working = true;
    expiry?.cancel();
    status = '正在准备协助，等待系统授权与服务启动';
    peer!.add('preparing');
    refresh();
    try {
      if (widget.controlRemote == null && await assistRole() == 'controller') throw const FormatException('当前设备设置为控制端，请先切换为被控制端');
      if (!mounted || epoch != id) return;
      final native = AttendedHost(
        videoFrame: (frame) {
          if (epoch != id || !accepted || !screen || !avcStarted) return;
          if (frame.isEmpty) {
            avcStarted = false;
            peer?.add('avc-unavailable');
          } else {
            videoAwaitingCredit++;
            peer?.add(frame);
          }
        },
      );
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
    if (!accepted || epoch != id || msg is! String || (msg.length > 80 && !(msg.startsWith('text ') && msg.length <= 2740))) return;
    lastSeen = DateTime.now();
    try {
      if (msg == 'input-caps') {
        if (Platform.isWindows) peer?.add('windows-input');
      } else if (Platform.isWindows && screen && msg == 'avc-caps') {
        peer?.add('avc-v1');
      } else if (Platform.isWindows && screen && msg == 'avc-start' && !avcStarted) {
        avcStarted = true;
        videoAwaitingCredit = 0;
        await host!.command(msg);
      } else if (Platform.isWindows && screen && avcStarted && (msg == 'avc-credit' || msg == 'avc-stop')) {
        if (msg == 'avc-stop') {
          avcStarted = false;
          videoAwaitingCredit = 0;
        } else {
          if (videoAwaitingCredit == 0) return;
          videoAwaitingCredit--;
        }
        await host!.command(msg);
      } else if (msg == 'text-caps' && Platform.isWindows) {
        peer?.add('unicode-text-v1');
      } else if (msg == 'preview-hd-caps' && Platform.isWindows && screen) {
        peer?.add('preview-hd-v1');
      } else if (msg == 'preview-caps') {
        peer?.add('preview-v2');
      } else if (msg == 'preview-ready') {
        adaptivePreview = true;
      } else if (msg == 'heartbeat') {
        if (await host!.command('ping') != 'ok' && epoch == id) end();
      } else if (RegExp(r'^preview [0-9]{1,3} [0-9]{3,4} [0-9]{2}$').hasMatch(msg)) {
        final values = msg.split(' ').skip(1).map(int.parse).toList();
        if (values[0] < 1 || values[0] > 240 || values[1] < 480 || values[1] > (Platform.isWindows ? 1920 : 1280) || values[2] < 35 || values[2] > (Platform.isWindows ? 92 : 80)) return;
        await host!.command(msg);
      } else if (Platform.isWindows && validNativeInput(msg)) {
        await dispatchInput(msg, id);
      } else if (msg == 'poll' && !frameBusy) {
        frameBusy = true;
        final data = pendingInputs > 0 ? '' : await host!.command(screen ? 'frame' : 'ping');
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
    } catch (e) {
      if (epoch == id) end('协助服务异常：$e');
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
      if (epoch == id && adaptivePreview) peer?.add('input-ack');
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
      final role = await assistRole();
      if (!mounted || epoch != id) return;
      if (widget.controlRemote == null && widget.requestInvite == null && role == 'host') throw const FormatException('请在设置中选择控制端');
      final u = parseAssistInvite(code.text);
      final ws = await connectInvite(u, id);
      if (!mounted || epoch != id) {
        await ws.close();
        return;
      }
      if (!(widget.controlRemote ?? widget.requestInvite == null)) {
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
          compression: CompressionOptions.compressionOff,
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
        if (!accepted && msg == 'preparing') {
          expiry?.cancel();
          status = '对方已同意，正在准备协助，请等待系统授权与服务启动';
          refresh();
          return;
        }
        if (!accepted && (msg == 'screen' || msg == 'blind')) {
          screen = msg == 'screen';
          accepted = true;
          choosing = false;
          status = screen ? '看屏并操作' : '仅操作 · 不接收屏幕画面';
          refresh();
          ws.add('input-caps');
          ws.add('preview-caps');
          ws.add('text-caps');
          if (screen) ws.add('preview-hd-caps');
          if (Platform.isAndroid && screen) ws.add('avc-caps');
          preview.displayHz = View.of(context).display.refreshRate;
          requestFrame(id);
          if (widget.routeInput == null) openEditor();
          return;
        }
        if (!accepted) return;
        if (msg == 'avc-v1') {
          avcCapable = true;
          syncVideo();
          return;
        }
        if (msg == 'avc-unavailable') {
          videoFailed();
          return;
        }
        if (msg == 'unicode-text-v1') {
          unicodeText = true;
          return;
        }
        if (msg == 'preview-hd-v1') {
          preview.hd = true;
          updatePreview();
          return;
        }
        if (msg == 'preview-v2') {
          adaptivePreview = true;
          ws.add('preview-ready');
          updatePreview();
          return;
        }
        if (msg == 'input-ack') {
          if (inputTimes.isNotEmpty) {
            final now = clock.elapsedMilliseconds;
            inputAckMs = now - inputTimes.removeFirst();
            lastAckAt = now;
            preview.observeInput(inputAckMs!, nowMs: now);
          }
          return;
        }
        if (msg == 'windows-input') {
          nativeInput = true;
          editor?.enableNativeInput();
          return;
        }
        if (screen && msg is List<int> && msg.length <= 3000000) {
          final data = msg is Uint8List ? msg : Uint8List.fromList(msg);
          if (receiveVideo(data)) return;
          image = data;
          frameRevision++;
          receivedFrameBytes += msg.length;
          editor?.frameAvailable();
          preview.observeFrame(clock.elapsedMilliseconds - requestedAt, clock.elapsedMilliseconds);
          if (editor?.viewerConnected != true) refresh();
        } else if (msg != 'tick') {
          end('会话数据异常');
          return;
        }
        poll?.cancel();
        frameRequested = false;
        final wait = !screen || !adaptivePreview ? 650 : preview.delayMs(clock.elapsedMilliseconds - requestedAt, empty: msg == 'tick');
        poll = Timer(Duration(milliseconds: wait), () => requestFrame(id));
      },
      onDone: () {
        if (epoch == id) end(ws.closeReason?.isNotEmpty == true ? ws.closeReason! : '对方已断开协助');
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
          sendInput('gesture ${[from.dx, from.dy, to.dx, to.dy].map((v) => (v * 10000).round()).join(" ")}');
        },
        child: child,
      );
    },
  );

  Widget frameRateSelector() => Wrap(
    spacing: 6,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      const Text('预览帧率'),
      for (final value in [30, 60, 0])
        ChoiceChip(label: Text(value == 0 ? '最高' : '$value 帧'), selected: preview.mode == value, onSelected: (_) => selectFrameRate(value)),
    ],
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
              title: const Text('配对成功'),
              scrollable: true,
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const ListTile(title: Text('连接方式'), trailing: Text('局域网直连')),
                  optionRow('显示方式', '分屏', '不分屏', splitChoice, (v) {
                    splitChoice = v;
                    refresh();
                  }),
                  optionRow('画面方向', '旋转 90°', '不旋转', rotateChoice, (v) {
                    rotateChoice = v;
                    refresh();
                  }),
                  frameRateSelector(),
                  const Text('画面随网速调整，优先保证按键响应。'),
                ],
              ),
              actions: [
                TextButton(onPressed: () => end(), child: const Text('取消')),
                FilledButton(
                  onPressed: splitChoice != null && rotateChoice != null ? applyChoices : null,
                  child: const Text('保存并开始控制'),
                ),
              ],
            ),
          ],
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: widget.routeInput == null,
        title: widget.routeInput == null ? const Text('远程协助') : null,
        actions: [
          if (accepted || !active) TextButton(onPressed: openEditor, child: const Text('GKME 编辑器')),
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
                if (screen) frameRateSelector(),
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
                if (!active && widget.sendRequest != null) FilledButton(onPressed: offer, child: const Text('重新连接')),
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
