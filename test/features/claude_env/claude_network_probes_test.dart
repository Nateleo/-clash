import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:fl_clash/features/claude_env/claude_network_probes.dart';
import 'package:flutter_test/flutter_test.dart';

class _StubAdapter implements HttpClientAdapter {
  _StubAdapter(this.handler);

  final (int status, String body) Function(Uri uri) handler;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final (status, body) = handler(options.uri);
    return ResponseBody.fromString(
      body,
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json; charset=utf-8'],
      },
    );
  }
}

void main() {
  test('parseCdnCgiTrace extracts key-value fields cleanly', () {
    const raw = '''
fl=123f45
h=claude.ai
ip=38.244.27.19
ts=1797045758.123
loc=US
colo=LAX
''';
    final parsed = parseCdnCgiTrace(raw);
    expect(parsed['ip'], '38.244.27.19');
    expect(parsed['loc'], 'US');
    expect(parsed['colo'], 'LAX');
  });

  test('maskClaudeIp masks middle segments of IPv4 and IPv6', () {
    expect(maskClaudeIp('38.244.27.19'), '38.*.*.19');
    expect(maskClaudeIp('2606:4700:4700::1111'), '2606:*:*:1111');
    expect(maskClaudeIp(null), '--');
  });

  test('parseClaudeStatusSummary orders primary Claude components first', () {
    const json = '''
{
  "components": [
    {"id": "c1", "name": "Claude Code", "status": "operational", "uptime": "99.77"},
    {"id": "c2", "name": "claude.ai", "status": "operational", "uptime": "99.61", "days": ["#8bc34a", "#f44336"]},
    {"id": "c3", "name": "Claude API (api.anthropic.com)", "status": "degraded_performance"}
  ]
}
''';
    final list = parseClaudeStatusSummary(json);
    expect(list.length, 3);
    expect(list[0].name, 'claude.ai');
    expect(list[0].days, ['#8bc34a', '#f44336']);
    expect(list[1].name, 'Claude API (api.anthropic.com)');
    expect(list[1].statusLabel, 'Degraded');
    expect(list[2].name, 'Claude Code');
  });

  test(
    'lookupDetailedIpInfo parses ipquery.io rich response cleanly',
    () async {
      final dio = Dio()
        ..httpClientAdapter = _StubAdapter((uri) {
          if (uri.host == 'api.ipquery.io') {
            return (
              200,
              jsonEncode({
                'ip': '38.244.27.19',
                'isp': {
                  'asn': 'AS174',
                  'org': 'Cogent Communications, LLC',
                  'isp': 'Cogent Communications, LLC',
                },
                'location': {
                  'country': 'United States',
                  'country_code': 'US',
                  'city': 'Los Angeles',
                  'state': 'California',
                  'timezone': 'America/Los_Angeles',
                },
                'risk': {
                  'is_vpn': false,
                  'is_proxy': false,
                  'is_tor': false,
                  'is_datacenter': false,
                },
              }),
            );
          }
          return (404, '{}');
        });
      final info = await lookupDetailedIpInfo(dio, '38.244.27.19');
      expect(info, isNotNull);
      expect(info!.countryCode, 'US');
      expect(info.countryName, '美国');
      expect(info.city, 'Los Angeles');
      expect(info.timezone, 'America/Los_Angeles');
      expect(info.asn, 'AS174');
      expect(info.isDatacenter, isFalse);
      expect(info.source, 'ipquery.io');
    },
  );

  test(
    'lookupDetailedIpInfo skips flat ipapi.is lacking country_code and falls back',
    () async {
      final dio = Dio()
        ..httpClientAdapter = _StubAdapter((uri) {
          if (uri.host == 'api.ipapi.is') {
            return (
              200,
              jsonEncode({
                'ip': '38.244.27.19',
                'company': 'NetLab',
                'city': 'Los Angeles',
                'country': 'United States',
                'timezone': 'America/Los_Angeles',
              }),
            );
          }
          if (uri.host == 'ipwho.is') {
            return (
              200,
              jsonEncode({
                'ip': '38.244.27.19',
                'success': true,
                'country': 'United States',
                'country_code': 'US',
                'region': 'California',
                'city': 'Los Angeles',
                'timezone': {'id': 'America/Los_Angeles', 'offset': -28800},
                'connection': {
                  'asn': 174,
                  'org': 'NetLab',
                  'isp': 'Cogent Communications',
                },
              }),
            );
          }
          return (503, '{}');
        });
      final info = await lookupDetailedIpInfo(dio, '38.244.27.19');
      expect(info, isNotNull);
      expect(info!.countryCode, 'US');
      expect(info.countryName, '美国');
      expect(info.city, 'Los Angeles');
      expect(info.timezone, 'America/Los_Angeles');
    },
  );
}
