import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:fl_clash/models/models.dart';

import '../claude_env_models.dart';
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
  webRtc,
  dnsLeak,
  timezone,
  cleanup,
  conflict,
  restore,
  environment,
}

class RouteEvidence {
  const RouteEvidence({required this.proxy, required this.tunnel});
  final bool proxy;
  final bool tunnel;

  static RouteEvidence mac(String proxyText, String route, int port) {
    String? get(String key) => RegExp(
      '^\\s*$key\\s*:\\s*(\\S+)',
      multiLine: true,
    ).firstMatch(proxyText)?.group(1);
    bool on(String name) => get('${name}Enable') == '1';
    bool matches(String name) =>
        on(name) &&
        {'127.0.0.1', 'localhost'}.contains(get('${name}Proxy')) &&
        get('${name}Port') == '$port';
    final pac = on('ProxyAutoConfig') || on('ProxyAutoDiscovery');
    return RouteEvidence(
      proxy:
          !pac &&
          matches('HTTP') &&
          matches('HTTPS') &&
          (!on('SOCKS') || matches('SOCKS')),
      tunnel: RegExp(
        r'^\s*interface:\s*utun\d+\s*$',
        multiLine: true,
      ).hasMatch(route),
    );
  }

  static RouteEvidence windows(Map data, String device, int port) {
    final flags = data['flags'];
    final enabled = flags is int ? flags & 2 != 0 : data['enabled'] == 1;
    final pac = flags is int ? flags & 12 != 0 : data['pac'] == true;
    final server = (data['proxy'] as String? ?? '').trim().toLowerCase();
    bool local(String endpoint) =>
        endpoint == '127.0.0.1:$port' || endpoint == 'localhost:$port';
    final protocols = <String, String>{};
    for (final item in server.split(';')) {
      final pair = item.split('=');
      if (pair.length == 2) protocols[pair.first.trim()] = pair.last.trim();
    }
    final matches =
        local(server) ||
        (protocols.containsKey('http') &&
            protocols.containsKey('https') &&
            protocols.values.every(local));
    return RouteEvidence(
      proxy: enabled && !pac && matches,
      tunnel:
          device.isNotEmpty && device == data['device'] && data['up'] == true,
    );
  }
}

const _windowsEvidence = r'''
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
$key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings'
$p = Get-ItemProperty $key -ErrorAction Stop
$bytes = (Get-ItemProperty "$key\Connections" -Name DefaultConnectionSettings -ErrorAction SilentlyContinue).DefaultConnectionSettings
$flags = if ($bytes.Length -ge 12) { [BitConverter]::ToUInt32($bytes,8) }
$r = Find-NetRoute -RemoteIPAddress '1.1.1.1' -ErrorAction SilentlyContinue |
  Where-Object { $null -ne $_.DestinationPrefix } | Select-Object -First 1
$a = if ($r) { Get-NetAdapter -IncludeHidden -InterfaceIndex $r.InterfaceIndex -ErrorAction SilentlyContinue }
@{flags=$flags; enabled=$p.ProxyEnable; proxy=$p.ProxyServer; pac=[bool]$p.AutoConfigURL;
  device=$r.InterfaceAlias; up=($a.Status -eq 'Up')} | ConvertTo-Json -Compress
''';

Future<String> _output(String path, List<String> args) async {
  final child = await Process.start(path, args);
  final stdout = const Utf8Decoder(
    allowMalformed: true,
  ).bind(child.stdout).join();
  unawaited(child.stderr.drain<void>());
  try {
    final output = await stdout.timeout(const Duration(seconds: 12));
    if (await child.exitCode != 0) throw SetupIssue.proxy;
    return output;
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
      'https://api.ipquery.io/$encoded?format=json',
      'https://ipwho.is/$encoded',
      'https://api.ipapi.is/?q=$encoded',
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

Future<void> flushSystemDnsCache() async {
  if (!Platform.isWindows) return;
  final root = Platform.environment['SystemRoot'];
  if (root == null || root.isEmpty) return;
  try {
    await _output('$root\\System32\\ipconfig.exe', ['/flushdns']);
  } catch (_) {}
}

Future<bool> verifyDnsClean(int port, String expectedCountryCode) async {
  final dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 6),
      receiveTimeout: const Duration(seconds: 8),
    ),
  );
  dio.httpClientAdapter = IOHttpClientAdapter(
    createHttpClient: () => HttpClient()
      ..badCertificateCallback = ((_, _, _) => false)
      ..findProxy = ((_) => 'PROXY 127.0.0.1:$port'),
  );
  try {
    final result = await probeDnsLeak(
      dio,
      expectedCountryCode: expectedCountryCode,
      deepScan: false,
    );
    return !(result.state == ProbeLoadState.ready && result.leakedToRestricted);
  } finally {
    dio.close(force: true);
  }
}

Future<bool> verifyWebRtcNoLeak(String exitIp) async {
  final probe = await probeWebRtcStun(
    deepScan: false,
    timeout: const Duration(seconds: 2),
  );
  return probe.ips.isEmpty || probe.ips.every((ip) => ip == exitIp);
}
