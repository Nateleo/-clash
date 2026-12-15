import 'dart:async';
import 'dart:convert';
import 'dart:io';

typedef BrowserMessage = Map<String, dynamic>;

List<String> chromeCandidates({
  required bool macOS,
  required Map<String, String> environment,
}) {
  if (macOS) {
    return [
      for (final base in [
        '/Applications',
        if (environment['HOME'] case final String home when home.isNotEmpty)
          '$home/Applications',
      ])
        '$base/Google Chrome.app/Contents/MacOS/Google Chrome',
    ];
  }
  return [
    for (final key in ['ProgramFiles', 'ProgramFiles(x86)', 'LOCALAPPDATA'])
      if (environment[key] case final String base when base.isNotEmpty)
        '$base\\Google\\Chrome\\Application\\chrome.exe',
  ];
}

Future<String?> findChrome() async {
  if (!Platform.isMacOS && !Platform.isWindows) return null;
  final paths = chromeCandidates(
    macOS: Platform.isMacOS,
    environment: Platform.environment,
  );
  for (final path in paths) {
    final file = File(path);
    if (!await file.exists()) continue;
    final actual = await file.resolveSymbolicLinks();
    if (Platform.isMacOS
        ? actual.endsWith('/Google Chrome.app/Contents/MacOS/Google Chrome')
        : actual.toLowerCase().endsWith(
            r'\google\chrome\application\chrome.exe',
          )) {
      return actual;
    }
  }
  return null;
}

// Use inherited, private pipes. A TCP debugging endpoint would expose the whole session.
const _windowsPipe = r'''
$ErrorActionPreference = 'Stop'
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public class ChromePipeHandles {
  [DllImport("kernel32.dll", SetLastError=true)]
  public static extern IntPtr GetStdHandle(int id);
  [DllImport("kernel32.dll", SetLastError=true)]
  public static extern bool SetHandleInformation(IntPtr handle, uint mask, uint flags);
}
'@
$inputHandle = [ChromePipeHandles]::GetStdHandle(-10)
$outputHandle = [ChromePipeHandles]::GetStdHandle(-11)
if (![ChromePipeHandles]::SetHandleInformation($inputHandle,1,1)) { throw 'stdin' }
if (![ChromePipeHandles]::SetHandleInformation($outputHandle,1,1)) { throw 'stdout' }
$info = [Diagnostics.ProcessStartInfo]::new()
$info.UseShellExecute = $false
$info.FileName = $env:FL_BROWSER
$info.Arguments = $env:FL_ARGS + ' --remote-debugging-io-pipes=' + $inputHandle + ',' + $outputHandle
$child = [Diagnostics.Process]::Start($info)
$child.WaitForExit()
''';

class BrowserPipe {
  BrowserPipe._(this._process, this._profile) {
    unawaited(_process.stderr.drain<void>());
    _process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitterForPipe())
        .listen(
          _receive,
          onDone: _disconnected,
          onError: (Object _) => _disconnected(),
        );
    unawaited(_process.stdin.done.catchError((Object _) => _disconnected()));
    exited = _process.exitCode.then((_) async {
      _disconnected();
      for (var i = 0; i < 5; i++) {
        try {
          if (await _profile.exists()) await _profile.delete(recursive: true);
          return;
        } on FileSystemException {
          await Future<void>.delayed(const Duration(milliseconds: 200));
        }
      }
      cleanupFailed = true;
    });
  }

  final Process _process;
  final Directory _profile;
  late final Future<void> exited;
  bool cleanupFailed = false;
  final _pending = <int, Completer<BrowserMessage>>{};
  int _sequence = 0;
  bool _ended = false;
  Future<void>? _closing;
  void Function(BrowserMessage)? onEvent;

  static Future<BrowserPipe> start(
    String executable,
    int port, {
    bool headless = false,
  }) async {
    if (port < 1 || port > 65535) throw ArgumentError.value(port);
    final profile = await Directory.systemTemp.createTemp('flclash-ai-');
    final args = [
      '--user-data-dir=${profile.path}',
      '--remote-debugging-pipe',
      '--webrtc-ip-handling-policy=disable_non_proxied_udp',
      '--proxy-server=http://127.0.0.1:$port',
      '--no-first-run',
      '--no-default-browser-check',
      '--disable-background-mode',
      '--disable-background-networking',
      '--disable-sync',
      '--disable-extensions',
      '--disable-component-update',
      if (headless) '--headless=new',
      'about:blank',
    ];
    try {
      final directory = await Directory('${profile.path}/Default').create();
      await File('${directory.path}/Preferences').writeAsString(
        jsonEncode({
          'webrtc': {'ip_handling_policy': 'disable_non_proxied_udp'},
          'profile': {
            'default_content_setting_values': {'geolocation': 2},
          },
        }),
        flush: true,
      );
      final Process child;
      if (Platform.isWindows) {
        final root = Platform.environment['SystemRoot']!;
        child = await Process.start(
          '$root\\System32\\WindowsPowerShell\\v1.0\\powershell.exe',
          ['-NoProfile', '-NonInteractive', '-Command', _windowsPipe],
          environment: {
            'FL_BROWSER': executable,
            'FL_ARGS': args.map((arg) => '"$arg"').join(' '),
          },
        );
      } else if (Platform.isMacOS) {
        child = await Process.start('/bin/sh', [
          '-c',
          r'exec "$@" 3<&0 4>&1 </dev/null 1>&2',
          'ai-browser',
          executable,
          ...args,
        ]);
      } else {
        throw UnsupportedError(Platform.operatingSystem);
      }
      return BrowserPipe._(child, profile);
    } catch (_) {
      await profile.delete(recursive: true);
      rethrow;
    }
  }

  void _disconnected() {
    if (_ended) return;
    _ended = true;
    for (final c in _pending.values) {
      c.completeError(StateError('Browser disconnected'));
    }
    _pending.clear();
    if (_closing == null) unawaited(close());
  }

  void _receive(String line) {
    try {
      final packet = jsonDecode(line) as BrowserMessage;
      if (!packet.containsKey('id')) {
        onEvent?.call(packet);
        return;
      }
      final reply = _pending.remove(packet['id']);
      if (reply == null) return;
      if (packet.containsKey('error')) {
        reply.completeError(StateError('${packet['error']['message']}'));
      } else {
        reply.complete(packet['result'] as BrowserMessage);
      }
    } catch (_) {
      _disconnected();
      unawaited(close());
    }
  }

  Future<BrowserMessage> call(
    String method, {
    BrowserMessage params = const {},
    String? session,
  }) async {
    if (_ended) throw StateError('Browser closed');
    final id = ++_sequence;
    final reply = Completer<BrowserMessage>();
    _pending[id] = reply;
    try {
      _process.stdin.add(
        utf8.encode(
          '${jsonEncode({'id': id, 'method': method, 'params': params, 'sessionId': ?session})}\x00',
        ),
      );
      final startingWindows = Platform.isWindows && id == 1;
      return await reply.future.timeout(
        Duration(seconds: startingWindows ? 25 : 8),
      );
    } finally {
      _pending.remove(id);
    }
  }

  Future<void> close() => _closing ??= _close();

  Future<void> _close() async {
    onEvent = null;
    if (!_ended) {
      try {
        await call('Browser.close').timeout(const Duration(seconds: 1));
      } catch (_) {}
    }
    unawaited(_process.stdin.close().catchError((Object _) {}));
    try {
      await exited.timeout(const Duration(seconds: 6));
    } on TimeoutException {
      _process.kill();
      await exited.timeout(const Duration(seconds: 3));
    }
  }
}

class LineSplitterForPipe extends StreamTransformerBase<String, String> {
  const LineSplitterForPipe();

  @override
  Stream<String> bind(Stream<String> stream) async* {
    final buffer = StringBuffer();
    await for (final chunk in stream) {
      var start = 0;
      while (true) {
        final end = chunk.indexOf('\x00', start);
        if (end < 0) break;
        buffer.write(chunk.substring(start, end));
        yield buffer.toString();
        buffer.clear();
        start = end + 1;
      }
      buffer.write(chunk.substring(start));
      if (buffer.length > 4194304) {
        throw const FormatException('Oversized response');
      }
    }
  }
}
