import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'claude_env_models.dart';

const standardStunEndpoints = <({String name, String host, int port})>[
  (name: 'Google', host: 'stun.l.google.com', port: 19302),
  (name: 'Cloudflare', host: 'stun.cloudflare.com', port: 3478),
  (name: 'BlackBerry', host: 'stun.voip.blackberry.com', port: 3478),
  (name: 'Twilio', host: 'global.stun.twilio.com', port: 3478),
];

const deepStunEndpoints = <({String name, String host, int port})>[
  ...standardStunEndpoints,
  (name: 'BiliBili', host: 'stun.chat.bilibili.com', port: 3478),
  (name: '小米Wi-Fi', host: 'stun.miwifi.com', port: 3478),
  (name: '芒果TV', host: 'stun.hitv.com', port: 3478),
  (name: 'NextCloud', host: 'stun.nextcloud.com', port: 3478),
];

const _stunMagicCookie = 0x2112A442;
const _stunBindingRequest = 0x0001;
const _stunBindingResponse = 0x0101;
const _attrMappedAddress = 0x0001;
const _attrXorMappedAddress = 0x0020;

Uint8List buildStunBindingRequest(Uint8List transactionId) {
  if (transactionId.length != 12) {
    throw ArgumentError.value(
      transactionId.length,
      'transactionId',
      'STUN transaction ID must be 12 bytes',
    );
  }
  final buffer = ByteData(20);
  buffer.setUint16(0, _stunBindingRequest);
  buffer.setUint16(2, 0);
  buffer.setUint32(4, _stunMagicCookie);
  final bytes = buffer.buffer.asUint8List();
  bytes.setRange(8, 20, transactionId);
  return bytes;
}

String? parseStunBindingResponse(Uint8List bytes, Uint8List expectedTxId) {
  if (bytes.length < 20 || expectedTxId.length != 12) {
    return null;
  }
  final data = ByteData.sublistView(bytes);
  if (data.getUint16(0) != _stunBindingResponse) {
    return null;
  }
  if (data.getUint32(4) != _stunMagicCookie) {
    return null;
  }
  for (var i = 0; i < 12; i++) {
    if (bytes[8 + i] != expectedTxId[i]) {
      return null;
    }
  }
  final msgLen = data.getUint16(2);
  final end = min(bytes.length, 20 + msgLen);
  var offset = 20;
  String? fallbackMapped;
  while (offset + 4 <= end) {
    final type = data.getUint16(offset);
    final len = data.getUint16(offset + 2);
    final valueStart = offset + 4;
    if (valueStart + len > end) {
      break;
    }
    if (type == _attrXorMappedAddress) {
      final ip = _decodeAddressAttr(bytes, valueStart, len, xor: true);
      if (ip != null) {
        return ip;
      }
    } else if (type == _attrMappedAddress) {
      fallbackMapped ??= _decodeAddressAttr(bytes, valueStart, len, xor: false);
    }
    final paddedLen = (len + 3) & ~3;
    offset = valueStart + paddedLen;
  }
  return fallbackMapped;
}

String? _decodeAddressAttr(
  Uint8List bytes,
  int start,
  int len, {
  required bool xor,
}) {
  if (len < 8) {
    return null;
  }
  final family = bytes[start + 1];
  if (family == 0x01 && len >= 8) {
    const cookieBytes = [0x21, 0x12, 0xA4, 0x42];
    final addr = [
      for (var i = 0; i < 4; i++)
        xor ? (bytes[start + 4 + i] ^ cookieBytes[i]) : bytes[start + 4 + i],
    ];
    return addr.join('.');
  }
  if (family == 0x02 && len >= 20) {
    final mask = [0x21, 0x12, 0xA4, 0x42, ...bytes.sublist(8, 20)];
    final raw = Uint8List(16);
    for (var i = 0; i < 16; i++) {
      raw[i] = xor ? (bytes[start + 4 + i] ^ mask[i]) : bytes[start + 4 + i];
    }
    return InternetAddress.fromRawAddress(raw).address;
  }
  return null;
}

bool isPublicIpAddress(String? value) {
  if (value == null) {
    return false;
  }
  final trimmed = value.trim();
  if (trimmed.isEmpty || trimmed.length > 45) {
    return false;
  }
  final parsed = InternetAddress.tryParse(trimmed);
  if (parsed == null) {
    return false;
  }
  if (parsed.type == InternetAddressType.IPv4) {
    final b = parsed.rawAddress;
    final a = b[0];
    final c = b[1];
    final d = b[2];
    if (a == 0 || a == 10 || a == 127 || a >= 224) {
      return false;
    }
    if (a == 100 && c >= 64 && c <= 127) {
      return false;
    }
    if (a == 169 && c == 254) {
      return false;
    }
    if (a == 172 && c >= 16 && c <= 31) {
      return false;
    }
    if (a == 192 && (c == 168 || (c == 0 && (d == 0 || d == 2)))) {
      return false;
    }
    if (a == 198 && (c == 18 || c == 19 || (c == 51 && d == 100))) {
      return false;
    }
    if (a == 203 && c == 0 && d == 113) {
      return false;
    }
    return true;
  }
  if (parsed.type == InternetAddressType.IPv6) {
    final b = parsed.rawAddress;
    if (parsed.isLoopback || parsed.isLinkLocal || parsed.isMulticast) {
      return false;
    }
    // RFC 4193 unique local addresses (fc00::/7) and documentation (2001:db8::/32).
    if ((b[0] & 0xFE) == 0xFC) {
      return false;
    }
    if (b[0] == 0x20 && b[1] == 0x01 && b[2] == 0x0D && b[3] == 0xB8) {
      return false;
    }
    return (b[0] & 0xE0) == 0x20;
  }
  return false;
}

Future<({List<WebRtcAttempt> attempts, List<String> ips, bool unavailable})>
probeWebRtcStun({
  bool deepScan = false,
  bool Function()? cancelled,
  Duration timeout = const Duration(seconds: 4),
}) async {
  final endpoints = deepScan ? deepStunEndpoints : standardStunEndpoints;
  final attempts = await Future.wait([
    for (final endpoint in endpoints)
      _probeSingleStun(endpoint, timeout, cancelled),
  ]);
  final uniqueIps = <String>[];
  for (final attempt in attempts) {
    for (final ip in attempt.ips) {
      if (!uniqueIps.contains(ip)) {
        uniqueIps.add(ip);
      }
    }
  }
  final anyComplete = attempts.any((a) => a.outcome == 'complete');
  return (
    attempts: attempts,
    ips: uniqueIps,
    unavailable: !anyComplete && uniqueIps.isEmpty,
  );
}

Future<WebRtcAttempt> _probeSingleStun(
  ({String name, String host, int port}) endpoint,
  Duration timeout,
  bool Function()? cancelled,
) async {
  RawDatagramSocket? socket;
  StreamSubscription<RawSocketEvent>? sub;
  Timer? timer;
  try {
    final addresses = await InternetAddress.lookup(
      endpoint.host,
      type: InternetAddressType.IPv4,
    ).timeout(timeout);
    if (addresses.isEmpty) {
      return WebRtcAttempt(service: endpoint.name, outcome: 'error');
    }
    final target = addresses.first;
    final random = Random.secure();
    final txId = Uint8List.fromList([
      for (var i = 0; i < 12; i++) random.nextInt(256),
    ]);
    final packet = buildStunBindingRequest(txId);
    socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    final completer = Completer<WebRtcAttempt>();

    timer = Timer(timeout, () {
      if (!completer.isCompleted) {
        completer.complete(
          WebRtcAttempt(service: endpoint.name, outcome: 'timeout'),
        );
      }
    });

    sub = socket.listen(
      (event) {
        if (event != RawSocketEvent.read || completer.isCompleted) {
          return;
        }
        final dg = socket?.receive();
        if (dg == null) {
          return;
        }
        final ip = parseStunBindingResponse(dg.data, txId);
        if (ip != null && isPublicIpAddress(ip)) {
          completer.complete(
            WebRtcAttempt(
              service: endpoint.name,
              outcome: 'complete',
              ips: [ip],
            ),
          );
        } else {
          completer.complete(
            WebRtcAttempt(service: endpoint.name, outcome: 'complete'),
          );
        }
      },
      onError: (_) {
        if (!completer.isCompleted) {
          completer.complete(
            WebRtcAttempt(service: endpoint.name, outcome: 'error'),
          );
        }
      },
    );

    if (cancelled?.call() == true) {
      return WebRtcAttempt(service: endpoint.name, outcome: 'cancelled');
    }
    socket.send(packet, target, endpoint.port);
    return await completer.future;
  } catch (_) {
    return WebRtcAttempt(service: endpoint.name, outcome: 'error');
  } finally {
    timer?.cancel();
    await sub?.cancel();
    socket?.close();
  }
}
