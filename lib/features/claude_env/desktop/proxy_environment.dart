import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'network_check.dart';

const _names = ['HTTP_PROXY', 'HTTPS_PROXY', 'ALL_PROXY'];
final _local = RegExp(
  r'^(?:(?:https?|socks(?:4a?|5h?)?)://)?(?:localhost|127\.0\.0\.1|\[::1\]):(\d{1,5})/?$',
  caseSensitive: false,
);

String? localProxyReplacement(String value, int port) {
  final match = _local.firstMatch(value);
  if (match == null || port < 1 || port > 65535) return null;
  final oldPort = int.parse(match[1]!);
  if (oldPort == port || oldPort == 0 || oldPort > 65535) return null;
  final scheme = value.toLowerCase().startsWith('socks')
      ? value.split('://').first
      : 'http';
  return '$scheme://127.0.0.1:$port';
}

typedef ProxyChange = ({String before, String after});

class ProxyEnvironment {
  final _saved = <String, ProxyChange>{};

  Future<void> sync(int port) async {
    final current = await read();
    for (final entry in current.entries) {
      final target = localProxyReplacement(entry.value, port);
      if (target != null) {
        _saved[entry.key] = (before: entry.value, after: target);
      }
    }
    if (_saved.isEmpty) return;
    await exchange(_saved);
    final applied = await read();
    if (_saved.entries.any((e) => applied[e.key] != e.value.after)) {
      throw SetupIssue.environment;
    }
  }

  Future<void> restore() async {
    if (_saved.isEmpty) return;
    await exchange({
      for (final item in _saved.entries)
        item.key: (before: item.value.after, after: item.value.before),
    });
    final current = await read();
    if (_saved.entries.any((e) => current[e.key] == e.value.after)) {
      throw SetupIssue.restore;
    }
    _saved.clear();
  }

  Future<Map<String, String>> read() async {
    if (Platform.isWindows) {
      final text = await _windows(r'''
$vars = @{}
foreach ($name in 'HTTP_PROXY','HTTPS_PROXY','ALL_PROXY') {
  $v = [Environment]::GetEnvironmentVariable($name,'User')
  if ($v -and $v -match '^[a-zA-Z0-9.:/\[\]]+$') { $vars[$name] = $v }
}
ConvertTo-Json -InputObject $vars -Compress
''');
      return (jsonDecode(text) as Map).cast<String, String>();
    }
    if (!Platform.isMacOS) return {};
    final entries = await Future.wait([
      for (final name in [..._names, ..._names.map((n) => n.toLowerCase())])
        _launch(['getenv', name]).then((v) => MapEntry(name, v)),
    ]);
    return Map.fromEntries(entries);
  }

  Future<void> exchange(Map<String, ProxyChange> changes) async {
    if (Platform.isWindows) {
      await _windows(
        r'''
$items = ConvertFrom-Json $env:FL_PROXY_EDITS
foreach ($item in $items) {
  $current = [Environment]::GetEnvironmentVariable($item.name,'User')
  if ($current -ceq $item.before) {
    [Environment]::SetEnvironmentVariable($item.name,$item.after,'User')
  }
}
''',
        edits: jsonEncode([
          for (final e in changes.entries)
            {'name': e.key, 'before': e.value.before, 'after': e.value.after},
        ]),
      );
      return;
    }
    for (final entry in changes.entries) {
      if (await _launch(['getenv', entry.key]) == entry.value.before) {
        await _launch(['setenv', entry.key, entry.value.after]);
      }
    }
  }

  Future<String> _launch(List<String> args) => _run('/bin/launchctl', args);

  Future<String> _windows(String script, {String? edits}) {
    final root = Platform.environment['SystemRoot']!;
    return _run(
      '$root\\System32\\WindowsPowerShell\\v1.0\\powershell.exe',
      [
        '-NoProfile',
        '-NonInteractive',
        '-Command',
        "\$ErrorActionPreference = 'Stop'\n$script",
      ],
      environment: {'FL_PROXY_EDITS': ?edits},
    );
  }

  Future<String> _run(
    String executable,
    List<String> args, {
    Map<String, String>? environment,
  }) async {
    final process = await Process.start(
      executable,
      args,
      environment: environment,
    );
    unawaited(process.stderr.drain<void>());
    final output = process.stdout
        .transform(const Utf8Decoder(allowMalformed: true))
        .join();
    try {
      final result = await output.timeout(const Duration(seconds: 12));
      if (await process.exitCode != 0) throw SetupIssue.environment;
      return result.trimRight();
    } on TimeoutException {
      process.kill();
      rethrow;
    }
  }
}
