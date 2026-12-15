import 'dart:async';

import 'package:fl_clash/common/proxy.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/claude_env/claude_env_provider.dart';
import 'package:fl_clash/features/claude_env/desktop/geo_target.dart';
import 'package:fl_clash/features/claude_env/desktop/location_controller.dart';
import 'package:fl_clash/features/claude_env/desktop/network_check.dart';
import 'package:fl_clash/features/claude_env/desktop/proxy_environment.dart';
import 'package:fl_clash/features/claude_env/desktop/system_timezone.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/ai_network_override.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Settings extends ProxyEnvironment {
  final vars = {
    'HTTP_PROXY': 'http://localhost:8080',
    'https_proxy': 'http://127.0.0.1:9090',
    'ALL_PROXY': 'socks5://[::1]:9876',
  };
  bool refuse = false;

  @override
  Future<Map<String, String>> read() async => {...vars};

  @override
  Future<void> exchange(Map<String, ProxyChange> changes) async {
    for (final e in changes.entries) {
      if (refuse && e.key == 'ALL_PROXY') continue;
      if (vars[e.key] == e.value.before) vars[e.key] = e.value.after;
    }
  }
}

class _Proxy implements SystemProxy {
  int actual = 8888;
  int writes = 0;
  bool ignoreFirst = false;
  bool reject = false;

  @override
  Future<bool> start(
    int port,
    List<String> bypassDomain,
    String? pacScript,
  ) async {
    writes++;
    if (!ignoreFirst || writes > 1) actual = port;
    return !reject;
  }

  @override
  Future<bool> stop() async {
    actual = 8888;
    return true;
  }
}

class _Timezone extends SystemTimezone {
  String current = 'Asia/Shanghai';
  bool auto = true;
  bool failWrite = false;

  @override
  bool get isWindowsHost => false;

  @override
  bool get isMacHost => true;

  @override
  Future<String?> readCurrentZone() async => current;

  @override
  Future<bool> readMacAutoTimezone() async => auto;

  @override
  Future<void> writeZone(String zone, {bool? macAutoTimezone}) async {
    if (failWrite) throw SetupIssue.timezone;
    current = zone;
    if (macAutoTimezone != null) auto = macAutoTimezone;
  }
}

class _Controller extends LocationController {
  final proxy = _Proxy();
  int chromeCalls = 0;
  int profileApplies = 0;
  int dnsFlushes = 0;
  bool traffic = true;
  bool dnsClean = true;
  bool webRtcClean = true;
  bool coreApplyOk = true;
  bool blockFailure = false;
  final blockReads = <bool>[];

  @override
  Future<bool> readUdpBlock() async {
    final enabled = ref.read(coreOptionsProvider).blockWebRtcUdp;
    blockReads.add(enabled);
    if (blockFailure && enabled) throw StateError('Core unavailable');
    return enabled;
  }

  Completer<bool>? held;

  @override
  final _Settings environment = _Settings();

  @override
  final _Timezone systemTimezone = _Timezone();

  @override
  late final SystemProxyQueue proxyQueue = SystemProxyQueue(proxy);

  @override
  Future<String?> chromePath() async {
    chromeCalls++;
    return null;
  }

  @override
  Future<bool> applyCoreProfile() async {
    profileApplies++;
    return coreApplyOk;
  }

  @override
  Future<void> flushDns() async {
    dnsFlushes++;
  }

  @override
  Future<GeoTarget> lookupTarget() async => GeoTarget.parse(const {
    'ip': '38.244.27.19',
    'location': {
      'city': 'Los Angeles',
      'country_code': 'US',
      'latitude': 34.05,
      'longitude': -118.24,
      'timezone': 'America/Los_Angeles',
    },
  }, '38.244.27.19')!;

  @override
  Future<bool> checkDns(String countryCode) async => dnsClean;

  @override
  Future<bool> checkWebRtcNoLeak(String exitIp) async => webRtcClean;

  @override
  Future<RouteEvidence> readRoute() async =>
      RouteEvidence(proxy: proxy.actual == 7899, tunnel: true);

  @override
  Future<bool> checkTraffic() async => held?.future ?? Future.value(traffic);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Controller controller;
  late ProviderContainer c;

  void setup({bool enabled = false}) {
    controller = _Controller();
    c = ProviderContainer(
      overrides: [
        locationControllerProvider.overrideWith(() => controller),
        safeModeProvider.overrideWithValue(false),
        profileProvider(null).overrideWithValue(null),
        realSelectedProxyStateProvider(
          GroupName.GLOBAL.name,
        ).overrideWithValue(const SelectedProxyState(proxyName: 'Example')),
      ],
    );
    addTearDown(c.dispose);
    c.read(runTimeProvider.notifier).value = 1;
    c.read(authorizedTunEnableProvider.notifier).value =
        TunAuthorizationState.authorized;
    c
        .read(networkSettingProvider.notifier)
        .update((s) => s.copyWith(systemProxy: enabled, pacMode: !enabled));
    c
        .read(patchClashConfigProvider.notifier)
        .update(
          (s) => s.copyWith(
            mode: Mode.rule,
            mixedPort: 7899,
            tun: s.tun.copyWith(enable: false),
          ),
        );
    c.listen(proxyStateProvider, (prev, next) {
      if (prev != next) unawaited(controller.proxyQueue.apply(next));
    });
    c.read(locationControllerProvider);
  }

  test('no Chrome is required to configure or restore the computer', () async {
    setup();
    final original = {...controller.environment.vars};
    await controller.configure();
    expect(controller.chromeCalls, 0);
    final previous = c.read(claudeEnvProvider).webRtcLeak;
    await c.read(claudeEnvProvider.notifier).runWebRtcCheck();
    expect(c.read(claudeEnvProvider).webRtcLeak, same(previous));
    expect(c.read(locationControllerProvider).phase, SessionPhase.ready);
    expect(controller.proxy.actual, 7899);
    expect(c.read(coreOptionsProvider).blockWebRtcUdp, isTrue);
    expect(c.read(updateParamsProvider).options.blockWebRtcUdp, isTrue);
    expect(c.read(patchClashConfigProvider).tun.enable, isTrue);
    expect(c.read(patchClashConfigProvider).mode, Mode.global);
    expect(controller.profileApplies, 1);
    expect(controller.dnsFlushes, 1);
    expect(controller.systemTimezone.current, 'America/Los_Angeles');
    expect(controller.systemTimezone.auto, isFalse);
    final overrides = c.read(profileOverridesProvider(null));
    expect(overrides.tun.strictRoute, isTrue);
    expect(overrides.tun.dnsHijack, ['any:53', 'tcp://any:53']);
    expect(overrides.dns.enhancedMode, DnsMode.fakeIp);
    expect(
      overrides.dns.nameserver,
      contains('https://1.1.1.1/dns-query#GLOBAL'),
    );
    expect(c.read(setupPatchProvider).appendSystemDns, isFalse);
    expect(controller.environment.vars['ALL_PROXY'], 'socks5://127.0.0.1:7899');
    expect(controller.environment.vars['HTTP_PROXY'], 'http://127.0.0.1:7899');
    await controller.launchChrome();
    expect(controller.chromeCalls, 1);
    expect(c.read(locationControllerProvider).issue, SetupIssue.browser);
    expect(c.read(locationControllerProvider).phase, SessionPhase.ready);
    expect(c.read(networkSettingProvider).systemProxy, isTrue);
    await controller.stop();
    expect(c.read(locationControllerProvider).phase, SessionPhase.idle);
    expect(controller.profileApplies, 2);
    expect(controller.systemTimezone.current, 'Asia/Shanghai');
    expect(controller.systemTimezone.auto, isTrue);
    expect(controller.environment.vars, original);
    expect(controller.proxy.actual, 8888);
    expect(c.read(networkSettingProvider).systemProxy, isFalse);
    expect(c.read(networkSettingProvider).pacMode, isTrue);
    expect(c.read(patchClashConfigProvider).tun.enable, isFalse);
    expect(c.read(patchClashConfigProvider).mode, Mode.rule);
    expect(c.read(coreOptionsProvider).blockWebRtcUdp, isFalse);
    expect(c.read(profileOverridesProvider(null)).tun.strictRoute, isFalse);
    expect(controller.blockReads, [true, false]);
  });

  test('persistent DNS leak rolls back configuration cleanly', () async {
    setup();
    controller.dnsClean = false;
    await controller.configure();
    expect(c.read(locationControllerProvider).issue, SetupIssue.dnsLeak);
    expect(c.read(locationControllerProvider).phase, SessionPhase.idle);
    expect(c.read(aiNetworkOverrideProvider), isNull);
    expect(controller.systemTimezone.current, 'Asia/Shanghai');
    expect(controller.proxy.actual, 8888);
  });

  test('WebRTC leak probe failure rolls back configuration', () async {
    setup();
    controller.webRtcClean = false;
    await controller.configure();
    expect(c.read(locationControllerProvider).issue, SetupIssue.webRtc);
    expect(c.read(aiNetworkOverrideProvider), isNull);
    expect(controller.systemTimezone.current, 'Asia/Shanghai');
  });

  test(
    'timezone failure rolls back configuration without keeping partial state',
    () async {
      setup();
      controller.systemTimezone.failWrite = true;
      await controller.configure();
      expect(c.read(locationControllerProvider).issue, SetupIssue.timezone);
      expect(c.read(aiNetworkOverrideProvider), isNull);
      expect(controller.systemTimezone.current, 'Asia/Shanghai');
      expect(controller.proxy.actual, 8888);
    },
  );

  test(
    'reapplies already enabled proxy and retries a stale readback',
    () async {
      setup(enabled: true);
      controller.proxy.ignoreFirst = true;
      await controller.configure();
      expect(controller.proxy.writes, 2);
      expect(controller.proxy.actual, 7899);
      expect(c.read(locationControllerProvider).phase, SessionPhase.ready);
      controller.environment.vars['ALL_PROXY'] = 'http://localhost:2020';
      await controller.stop();
      expect(c.read(networkSettingProvider).systemProxy, isTrue);
      expect(controller.environment.vars['ALL_PROXY'], 'http://localhost:2020');
    },
  );

  test('missing confirmation from the core cancels configuration', () async {
    setup();
    controller.blockFailure = true;
    await controller.configure();
    expect(c.read(locationControllerProvider).issue, SetupIssue.webRtc);
    expect(controller.blockReads, [true, false]);
    expect(controller.proxy.actual, 8888);
    expect(c.read(aiNetworkOverrideProvider), isNull);
  });

  test(
    'partial native failure cannot pass even if current port matches',
    () async {
      setup();
      controller.proxy.reject = true;
      await controller.configure();
      expect(c.read(locationControllerProvider).issue, SetupIssue.proxy);
      expect(controller.proxy.writes, 2);
      expect(controller.proxy.actual, 8888);
      expect(c.read(aiNetworkOverrideProvider), isNull);
    },
  );

  test('missing Chrome on direct launch never edits the network', () async {
    setup();
    await controller.launchChrome();
    expect(controller.chromeCalls, 1);
    expect(controller.proxy.writes, 0);
    expect(c.read(locationControllerProvider).issue, SetupIssue.browser);
    expect(c.read(aiNetworkOverrideProvider), isNull);
  });

  test(
    'failed TUN traffic check rolls back before touching environment',
    () async {
      setup();
      controller.traffic = false;
      await controller.configure();
      expect(c.read(locationControllerProvider).issue, SetupIssue.probe);
      expect(c.read(aiNetworkOverrideProvider), isNull);
      expect(controller.proxy.actual, 8888);
      expect(
        controller.environment.vars['HTTP_PROXY'],
        'http://localhost:8080',
      );
    },
  );

  test('partial environment writes roll back automatically', () async {
    setup();
    final original = {...controller.environment.vars};
    controller.environment.refuse = true;
    await controller.configure();
    expect(c.read(locationControllerProvider).issue, SetupIssue.environment);
    expect(controller.environment.vars, original);
    expect(c.read(aiNetworkOverrideProvider), isNull);
  });

  test('cancel during packet check cannot reactivate the session', () async {
    setup();
    controller.held = Completer<bool>();
    final start = controller.configure();
    await pumpEventQueue();
    final stop = controller.stop();
    controller.held!.complete(true);
    await Future.wait([start, stop]);
    expect(c.read(locationControllerProvider).phase, SessionPhase.idle);
    expect(c.read(aiNetworkOverrideProvider), isNull);
    expect(controller.proxy.actual, 8888);
  });

  test('remote, authenticated and invalid proxy values are not rewritten', () {
    for (final v in [
      'http://proxy.example.test:8080',
      'http://name@localhost:8888',
      'http://localhost:99999',
      'http://127.0.0.1:7899',
      'http://localhost:8080/a',
    ]) {
      expect(localProxyReplacement(v, 7899), isNull);
    }
  });

  test('dormant PAC is ignored but active PAC and mixed ports fail', () {
    const input = {
      'flags': 3,
      'enabled': 1,
      'pac': true,
      'proxy': 'http=localhost:7899;https=127.0.0.1:7899',
    };
    expect(RouteEvidence.windows(input, 'FlClash', 7899).proxy, isTrue);
    expect(
      RouteEvidence.windows({...input, 'flags': 7}, 'FlClash', 7899).proxy,
      isFalse,
    );
    expect(
      RouteEvidence.windows({...input, 'flags': 11}, 'FlClash', 7899).proxy,
      isFalse,
    );
    expect(
      RouteEvidence.windows(
        {...input, 'proxy': 'http=localhost:7899;https=localhost:8888'},
        'FlClash',
        7899,
      ).proxy,
      isFalse,
    );
  });
}
