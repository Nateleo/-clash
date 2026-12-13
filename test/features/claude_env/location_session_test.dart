import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/claude_env/desktop/browser_pipe.dart';
import 'package:fl_clash/features/claude_env/desktop/geo_target.dart';
import 'package:fl_clash/features/claude_env/desktop/location_browser.dart';
import 'package:fl_clash/features/claude_env/desktop/location_controller.dart';
import 'package:fl_clash/features/claude_env/desktop/network_check.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/ai_network_override.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _ip = '192.0.2.55';
const _city = {
  'city': 'San Francisco',
  'country_code': 'US',
  'latitude': 37.77492,
  'longitude': -122.41945,
  'timezone': 'America/Los_Angeles',
};
const _data = {'ip': _ip, 'location': _city};
const _proxy = '''
<dictionary> {
  HTTPEnable : 1
  HTTPProxy : 127.0.0.1
  HTTPPort : 7890
  HTTPSEnable : 1
  HTTPSProxy : 127.0.0.1
  HTTPSPort : 7890
}
''';

void main() {
  test('both HTTPS sources must describe the same requested address', () {
    final parsed = GeoTarget.parse(_data, _ip)!;
    expect(parsed.latitude, 37.77);
    expect(parsed.longitude, -122.42);
    expect(parsed.zone, 'America/Los_Angeles');
    final fallback = GeoTarget.parse({
      ..._city,
      'ip': _ip,
      'timezone': {'id': _city['timezone']},
    }, _ip);
    expect(fallback?.country, 'US');
    expect(GeoTarget.parse(_data, '192.0.2.56'), isNull);
    expect(GeoTarget.parse({..._data, 'success': false}, _ip), isNull);
  });

  test(
    'missing and impossible locations never fall back to a real position',
    () {
      for (final edit in <Map<String, Object?>>[
        {'latitude': null},
        {'latitude': double.nan},
        {'longitude': 181},
        {'latitude': 0, 'longitude': 0},
        {'country_code': 'US;'},
        {'timezone': 'Bad zone'},
        {'timezone': null},
        {'city': ''},
      ]) {
        expect(
          GeoTarget.parse({
            'ip': _ip,
            'location': {..._city, ...edit},
          }, _ip),
          isNull,
        );
      }
    },
  );

  test(
    'pipe handles fragmented unicode and several frames in one read',
    () async {
      final bytes = utf8.encode('A\u263a\x00B\x00C\x00');
      final stream = Stream<List<int>>.fromIterable([
        bytes.sublist(0, 2),
        bytes.sublist(2),
      ]);
      expect(
        await stream
            .transform(utf8.decoder)
            .transform(const LineSplitterForPipe())
            .toList(),
        ['A\u263a', 'B', 'C'],
      );
    },
  );

  test('macOS checks both proxy protocols and an active utun route', () {
    final match = RouteEvidence.mac(_proxy, '   interface: utun10\n', 7890);
    expect(match.proxy, isTrue);
    expect(match.tunnel, isTrue);
    expect(RouteEvidence.mac(_proxy, 'interface: en0', 7890).tunnel, isFalse);
    expect(RouteEvidence.mac(_proxy, '', 7891).proxy, isFalse);
    expect(
      RouteEvidence.mac('${_proxy}ProxyAutoConfigEnable : 1', '', 7890).proxy,
      isFalse,
    );
    expect(
      RouteEvidence.mac(
        _proxy.replaceFirst('HTTPSEnable : 1', 'HTTPSEnable : 0'),
        '',
        7890,
      ).proxy,
      isFalse,
    );
  });

  test(
    'Windows requires the intended adapter, its status and matching port',
    () {
      const read = {
        'proxy': '127.0.0.1:7890',
        'enabled': 1,
        'up': true,
        'device': 'FlClash',
      };
      final ok = RouteEvidence.windows(read, 'FlClash', 7890);
      expect(ok.tunnel && ok.proxy, isTrue);
      expect(RouteEvidence.windows(read, 'Another', 7890).tunnel, isFalse);
      expect(
        RouteEvidence.windows({...read, 'up': false}, 'FlClash', 7890).tunnel,
        isFalse,
      );
      expect(
        RouteEvidence.windows({...read, 'pac': true}, 'FlClash', 7890).proxy,
        isFalse,
      );
    },
  );

  test(
    'a different connection or a direct connection cannot pass the TUN check',
    () {
      final verify = tunnelConnection(40001);
      final row = TrackerInfo(
        id: 'one',
        start: DateTime.utc(2026),
        metadata: const Metadata(
          sourcePort: '40001',
          destinationIP: '1.1.1.1',
          destinationPort: '443',
        ),
        chains: const ['Proxy', 'GLOBAL'],
        rule: '',
        rulePayload: '',
      );
      expect(verify([row]), isTrue);
      expect(verify([row.copyWith.metadata(sourcePort: '40002')]), isFalse);
      expect(
        verify([
          row.copyWith(chains: ['DIRECT', 'GLOBAL']),
        ]),
        isFalse,
      );
      expect(
        verify([
          row.copyWith(chains: ['Proxy']),
        ]),
        isFalse,
      );
      expect(verify([]), isFalse);
    },
  );

  test(
    'temporary overrides do not replace the saved profile or unrelated edits',
    () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final hold = c.listen(configProvider, (_, _) {});
      addTearDown(hold.close);
      final patch = c.read(patchClashConfigProvider.notifier);
      final network = c.read(networkSettingProvider.notifier);
      patch.update(
        (v) => v.copyWith(mode: Mode.rule, tun: v.tun.copyWith(enable: false)),
      );
      network.update((v) => v.copyWith(systemProxy: false, pacMode: true));
      final owner = c.read(aiNetworkOverrideProvider.notifier);
      owner.begin(
        c.read(patchClashConfigProvider),
        c.read(networkSettingProvider),
      );
      patch.update(
        (v) => v.copyWith(
          mode: Mode.global,
          tun: v.tun.copyWith(enable: true),
          mixedPort: 8090,
        ),
      );
      network.update((v) => v.copyWith(systemProxy: true, pacMode: false));
      owner.begin(
        c.read(patchClashConfigProvider),
        c.read(networkSettingProvider),
      );
      final saved = c.read(configProvider);
      expect(saved.patchClashConfig.mode, Mode.rule);
      expect(saved.patchClashConfig.tun.enable, isFalse);
      expect(saved.patchClashConfig.mixedPort, 8090);
      expect(saved.networkProps.systemProxy, isFalse);
      expect(saved.networkProps.pacMode, isTrue);
      final original = c.read(aiNetworkOverrideProvider)!;
      patch.update(original.restoreClash);
      network.update(original.restoreNetwork);
      owner.finish();
      expect(c.read(configProvider), saved);
    },
  );

  test(
    'safe mode refuses changes and repeated cancellation is harmless',
    () async {
      final c = ProviderContainer(
        overrides: [safeModeProvider.overrideWithValue(true)],
      );
      addTearDown(c.dispose);
      final control = c.read(locationControllerProvider.notifier);
      await control.configure();
      expect(c.read(locationControllerProvider).issue, SetupIssue.stopped);
      await control.launchChrome();
      expect(c.read(locationControllerProvider).issue, SetupIssue.stopped);
      await control.stop();
      await control.stop();
      expect(c.read(aiNetworkOverrideProvider), isNull);
    },
  );

  test(
    'only Google Chrome stable is considered on either desktop platform',
    () {
      final mac = chromeCandidates(macOS: true, environment: {'HOME': '/test'});
      expect(mac, [
        '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
        '/test/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
      ]);
      final windows = chromeCandidates(
        macOS: false,
        environment: {'ProgramFiles': 'P', 'LOCALAPPDATA': 'U'},
      );
      expect(windows, [
        r'P\Google\Chrome\Application\chrome.exe',
        r'U\Google\Chrome\Application\chrome.exe',
      ]);
      expect(chromeCandidates(macOS: false, environment: {}), isEmpty);
    },
  );

  if (Platform.environment['FLCLASH_TEST_AI_BROWSER'] == '1') {
    test('Chrome sends no UDP to a local STUN listener', () async {
      final socket = await RawDatagramSocket.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      addTearDown(socket.close);
      var received = 0;
      socket.listen((event) {
        if (event == RawSocketEvent.read && socket.receive() != null) {
          received++;
        }
      });
      final pipe = await BrowserPipe.start(
        (await findChrome())!,
        1,
        headless: true,
      );
      addTearDown(pipe.close);
      final info = await pipe.call('Target.getTargets');
      final target = (info['targetInfos'] as List).firstWhere(
        (t) => t['type'] == 'page',
      );
      final session = await pipe.call(
        'Target.attachToTarget',
        params: {'targetId': target['targetId'], 'flatten': true},
      );
      final response = await pipe.call(
        'Runtime.evaluate',
        session: session['sessionId'] as String,
        params: {
          'awaitPromise': true,
          'returnByValue': true,
          'expression':
              '''
            (async () => {
              const peer = new RTCPeerConnection({
                iceServers: [{urls: 'stun:127.0.0.1:${socket.port}'}]
              });
              let udp = 0;
              peer.onicecandidate = ({candidate}) => {
                if (candidate?.protocol === 'udp') udp++;
              };
              try {
                peer.createDataChannel('local-stun-check');
                await peer.setLocalDescription(await peer.createOffer());
                await new Promise(resolve => setTimeout(resolve, 3200));
                return udp;
              } finally {
                peer.close();
              }
            })()
          ''',
        },
      );
      expect(response['exceptionDetails'], isNull);
      expect(response['result']['value'], 0);
      expect(received, 0);
    });
    test(
      'invalid time zone closes the temporary Chrome instead of continuing',
      () async {
        final exe = await findChrome();
        final invalid = GeoTarget.parse({
          'ip': _ip,
          'location': {..._city, 'timezone': 'Nonexistent/TestZone'},
        }, _ip);
        await expectLater(
          LocationBrowser.launch(exe!, invalid!, 1, localTest: true),
          throwsStateError,
        );
      },
    );
    test(
      'Chrome denies native location and verifies virtual coordinates and UDP blocking on two pages',
      () async {
        final exe = await findChrome();
        expect(exe, isNotNull);
        final b = await LocationBrowser.launch(
          exe!,
          GeoTarget.parse(_data, _ip)!,
          1,
          localTest: true,
        );
        try {
          expect(b.locale, 'en-US');
          expect(b.offsetMinutes, anyOf(-480, -420));
          expect(b.failed, isFalse);
        } finally {
          await b.close();
          await b.close();
        }
        expect(b.cleanupFailed, isFalse);
      },
    );
  }
}
