import 'dart:typed_data';

import 'package:fl_clash/features/claude_env/claude_stun_probe.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('buildStunBindingRequest produces valid 20-byte RFC 5389 header', () {
    expect(standardStunEndpoints.length, 4);
    expect(deepStunEndpoints.length, 8);
    final txId = Uint8List.fromList(List.generate(12, (i) => i + 1));
    final packet = buildStunBindingRequest(txId);
    expect(packet.length, 20);
    expect(packet[0], 0x00);
    expect(packet[1], 0x01);
    expect(packet[4], 0x21);
    expect(packet[5], 0x12);
    expect(packet[6], 0xA4);
    expect(packet[7], 0x42);
    expect(packet.sublist(8, 20), txId);
  });

  test('parseStunBindingResponse decodes XOR-MAPPED-ADDRESS IPv4', () {
    final txId = Uint8List.fromList(List.generate(12, (i) => i + 10));
    // Target IP 38.244.27.19 XORed with magic cookie 0x21 0x12 0xA4 0x42.
    final xoredIp = [38 ^ 0x21, 244 ^ 0x12, 27 ^ 0xA4, 19 ^ 0x42];
    final response = Uint8List.fromList([
      0x01,
      0x01,
      0x00,
      0x0C,
      0x21,
      0x12,
      0xA4,
      0x42,
      ...txId,
      0x00,
      0x20,
      0x00,
      0x08,
      0x00,
      0x01,
      0x00,
      0x00,
      ...xoredIp,
    ]);
    expect(parseStunBindingResponse(response, txId), '38.244.27.19');

    final wrongTxId = Uint8List.fromList(List.filled(12, 99));
    expect(parseStunBindingResponse(response, wrongTxId), isNull);
  });

  test('parseStunBindingResponse falls back to MAPPED-ADDRESS IPv4', () {
    final txId = Uint8List.fromList(List.generate(12, (i) => i));
    final response = Uint8List.fromList([
      0x01,
      0x01,
      0x00,
      0x0C,
      0x21,
      0x12,
      0xA4,
      0x42,
      ...txId,
      0x00,
      0x01,
      0x00,
      0x08,
      0x00,
      0x01,
      0x12,
      0x34,
      8,
      8,
      8,
      8,
    ]);
    expect(parseStunBindingResponse(response, txId), '8.8.8.8');
  });

  test('isPublicIpAddress filters private, CGNAT, loopback, and ULA', () {
    expect(isPublicIpAddress('38.244.27.19'), isTrue);
    expect(isPublicIpAddress('1.1.1.1'), isTrue);
    expect(isPublicIpAddress('2606:4700:4700::1111'), isTrue);

    expect(isPublicIpAddress('127.0.0.1'), isFalse);
    expect(isPublicIpAddress('10.0.0.1'), isFalse);
    expect(isPublicIpAddress('172.16.5.4'), isFalse);
    expect(isPublicIpAddress('192.168.1.1'), isFalse);
    expect(isPublicIpAddress('100.64.0.1'), isFalse);
    expect(isPublicIpAddress('169.254.1.1'), isFalse);
    expect(isPublicIpAddress('fc00::1'), isFalse);
    expect(isPublicIpAddress('2001:db8::1'), isFalse);
    expect(isPublicIpAddress('not-an-ip'), isFalse);
  });
}
