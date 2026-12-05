import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

String assistConnectionError(Object error) {
  if (error is FormatException) return error.message;
  if (error is HandshakeException) return '协助连接未通过设备证书验证，请重新发送邀请。';
  if (error is WebSocketException) return '协助端未接受这次连接。邀请可能已失效，或回连地址与请求设备不匹配。请重新发起协助。';
  if (error is SocketException || error is TimeoutException) return '无法连到发起设备的协助端口。请确认邀请仍然有效，并检查两端之间的路由和防火墙。';
  return '协助连接未能建立，请重新发起协助。';
}

String certificatePin(String pem) {
  final der = base64Decode(pem.replaceAll(RegExp(r'-----[^-]+-----|\s'), ''));
  return sha256.convert(der).toString();
}

Uri parseAssistInvite(String text) {
  final u = Uri.parse(text.trim());
  if (u.scheme != 'yanyi-assist' ||
      !u.hasPort ||
      u.port <= 0 ||
      u.port > 65535 ||
      u.userInfo.isNotEmpty ||
      u.hasQuery ||
      u.hasFragment ||
      InternetAddress.tryParse(u.host)?.type != InternetAddressType.IPv4 ||
      u.pathSegments.length != 2 ||
      !RegExp(r'^[0-9a-f]{64}$').hasMatch(u.pathSegments.first) ||
      !RegExp(r'^[A-Za-z0-9_-]{32}$').hasMatch(u.pathSegments.last)) {
    throw const FormatException('邀请格式不正确');
  }
  return u;
}

HttpClient assistClient(Uri invitation) {
  final client = HttpClient(context: SecurityContext(withTrustedRoots: false));
  client.connectionTimeout = const Duration(seconds: 8);
  client.findProxy = (_) => 'DIRECT';
  client.badCertificateCallback = (cert, host, port) =>
      host == invitation.host && port == invitation.port && sha256.convert(cert.der).toString() == invitation.pathSegments.first;
  return client;
}
