import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:fl_clash/models/models.dart';

import '../claude_network_probes.dart';
import '../claude_stun_probe.dart';
import 'geo_target.dart';

enum SetupIssue implements Exception {
  stopped,
  browser,
  node,
  permission,
  proxy,
  route,
  probe,
  location,
  changed,
  browserCheck,
  cleanup,
  conflict,
}

class RouteEvidence {
  const RouteEvidence({
    required this.proxy,
    required this.tunnel,
    required this.busy,
  });
  final bool proxy;
  final bool tunnel;
  final bool busy;

  static RouteEvidence mac(String proxyText, String route, int port) {
    String? get(String key) => RegExp(
      '^\\s*$key\\s*:\\s*(\\S+)',
      multiLine: true,
    ).firstMatch(proxyText)?.group(1);
    bool on(String name) => get('${name}Enable') == '1';
    bool matches(String name) =>
        on(name) &&
        get('${name}Proxy') == '127.0.0.1' &&
        get('${name}Port') == '$port';
    final pac = on('ProxyAutoConfig') || on('ProxyAutoDiscovery');
    return RouteEvidence(
      proxy: !pac && matches('HTTP') && matches('HTTPS'),
      tunnel: RegExp(
        r'^\s*interface:\s*utun\d+\s*$',
        multiLine: true,
      ).hasMatch(route),
      busy: pac || on('HTTP') || on('HTTPS') || on('SOCKS'),
    );
  }

  static RouteEvidence windows(Map data, String device, int port) {
    final enabled = data['enabled'] == 1;
    final pac = data['pac'] == true;
    return RouteEvidence(
      proxy: enabled && !pac && data['proxy'] == '127.0.0.1:$port',
      tunnel:
          device.isNotEmpty && device == data['device'] && data['up'] == true,
      busy: enabled || pac,
    );
  }
}

const _windowsEvidence = r'''
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
$p = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings'
$r = Find-NetRoute -RemoteIPAddress '1.1.1.1' -ErrorAction SilentlyContinue |
  Where-Object { $null -ne $_.DestinationPrefix } | Select-Object -First 1
$a = if ($r) { Get-NetAdapter -IncludeHidden -InterfaceIndex $r.InterfaceIndex -ErrorAction SilentlyContinue }
@{enabled=$p.ProxyEnable; proxy=$p.ProxyServer; pac=[bool]$p.AutoConfigURL;
  device=$r.InterfaceAlias; up=($a.Status -eq 'Up')} | ConvertTo-Json -Compress
''';

Future<String> _output(String path, List<String> args) async {
  final child = await Process.start(path, args);
  final stdout = utf8.decoder.bind(child.stdout).join();
  unawaited(child.stderr.drain<void>());
  try {
    return await stdout.timeout(const Duration(seconds: 6));
  } on TimeoutException {
    child.kill();
    rethrow;
  }
}

Future<RouteEvidence> readRouteEvidence(String device, int port) async {
  if (Platform.isMacOS) {
    final proxy = await _output('/usr/sbin/scutil', ['--proxy']);
    if (!proxy.contains('<dictionary>')) throw SetupIssue.proxy;
    return RouteEvidence.mac(
      proxy,
      await _output('/sbin/route', ['-n', 'get', '1.1.1.1']),
      port,
    );
  }
  final root = Platform.environment['SystemRoot']!;
  final json = await _output(
    '$root\\System32\\WindowsPowerShell\\v1.0\\powershell.exe',
    ['-NoProfile', '-NonInteractive', '-Command', _windowsEvidence],
  );
  return RouteEvidence.windows(jsonDecode(json) as Map, device, port);
}

bool Function(List<TrackerInfo>) tunnelConnection(int port) {
  return (items) => items.any(
    (row) =>
        row.metadata.sourcePort == '$port' &&
        row.metadata.destinationPort == '443' &&
        (row.metadata.destinationIP == '1.1.1.1' ||
            row.metadata.host == '1.1.1.1') &&
        row.chains.contains('GLOBAL') &&
        !{'DIRECT', 'REJECT', 'REJECT-DROP'}.contains(row.chains.first),
  );
}

Future<bool> verifyTunnelTraffic(
  Future<bool> Function(bool Function(List<TrackerInfo>)) readConnections,
) async {
  SecureSocket? tls;
  try {
    tls = await SecureSocket.connect(
      '1.1.1.1',
      443,
      timeout: const Duration(seconds: 6),
    );
    for (var i = 0; i < 4; i++) {
      if (await readConnections(tunnelConnection(tls.port))) return true;
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
    return false;
  } catch (_) {
    return false;
  } finally {
    tls?.destroy();
  }
}

class ExitLookup {
  ExitLookup(int port) {
    _dio.httpClientAdapter = IOHttpClientAdapter(
      createHttpClient: () => HttpClient()
        ..badCertificateCallback = ((_, _, _) => false)
        ..findProxy = ((_) => 'PROXY 127.0.0.1:$port'),
    );
  }
  final _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 6),
      receiveTimeout: const Duration(seconds: 6),
      followRedirects: false,
    ),
  );

  void close() => _dio.close(force: true);

  Future<String> exitIp() async {
    final ip = await fetchTraceExitIp(_dio, 'https://claude.ai/cdn-cgi/trace');
    if (!isPublicIpAddress(ip)) throw SetupIssue.location;
    return ip!;
  }

  Future<GeoTarget> target() async {
    final ip = await exitIp();
    final encoded = Uri.encodeComponent(ip);
    for (final url in [
      'https://api.ipapi.is/?q=$encoded',
      'https://ipwho.is/$encoded',
    ]) {
      try {
        final response = await _dio
            .get<Object?>(url)
            .timeout(const Duration(seconds: 8));
        final info = GeoTarget.parse(response.data, ip);
        if (info != null) return info;
      } catch (_) {}
    }
    throw SetupIssue.location;
  }
}
