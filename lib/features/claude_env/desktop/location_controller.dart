import 'dart:async';

import 'package:fl_clash/common/proxy.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/ai_network_override.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/core.dart';
import 'package:fl_clash/providers/state.dart';
import 'package:flutter/foundation.dart' show protected;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'browser_pipe.dart';
import 'geo_target.dart';
import 'location_browser.dart';
import 'network_check.dart';
import 'proxy_environment.dart';
import 'system_timezone.dart';

enum SessionPhase { idle, network, ready, checking, active, closing }

class LocationState {
  const LocationState(
    this.phase, {
    this.issue,
    this.detail = '',
    this.port = 0,
  });
  final SessionPhase phase;
  final SetupIssue? issue;
  final String detail;
  final int port;
}

final locationControllerProvider =
    NotifierProvider<LocationController, LocationState>(LocationController.new);

class LocationController extends Notifier<LocationState> {
  LocationBrowser? _browser;
  Timer? _monitor;
  ExitLookup? _lookup;
  String? _node;
  int _port = 0;
  bool _cancelled = false;
  Future<void>? _work;
  Future<void>? _closing;
  final _environment = ProxyEnvironment();
  final _timezone = SystemTimezone();

  @override
  LocationState build() {
    ref.onDispose(() {
      _cancelled = true;
      _monitor?.cancel();
      _lookup?.close();
      unawaited(_browser?.close());
      unawaited(_environment.restore().catchError((Object _) {}));
      if (_timezone.isWindowsHost) {
        unawaited(_timezone.restore().catchError((Object _) {}));
      }
    });
    return const LocationState(SessionPhase.idle);
  }

  bool get _running => ref.read(isStartProvider) && !ref.read(suspendProvider);

  String get _selection =>
      ref.read(realSelectedProxyStateProvider(GroupName.GLOBAL.name)).proxyName;

  bool get _unchanged {
    final clash = ref.read(patchClashConfigProvider);
    final network = ref.read(networkSettingProvider);
    return _running &&
        _node == _selection &&
        _port == clash.mixedPort &&
        clash.mode == Mode.global &&
        clash.tun.enable &&
        network.systemProxy &&
        !network.pacMode &&
        network.authentication.credentials.isEmpty;
  }

  @protected
  Future<String?> chromePath() => findChrome();

  @protected
  ProxyEnvironment get environment => _environment;

  @protected
  SystemTimezone get systemTimezone => _timezone;

  @protected
  SystemProxyQueue? get proxyQueue => systemProxyQueue;

  @protected
  Future<bool> applyCoreProfile() => ref
      .read(setupActionProvider.notifier)
      .applyProfile(silence: true, force: true);

  @protected
  Future<void> flushDns() => flushSystemDnsCache();

  @protected
  Future<GeoTarget> lookupTarget() async {
    final lookup = ExitLookup(_port);
    try {
      return await lookup.target();
    } finally {
      lookup.close();
    }
  }

  @protected
  Future<bool> checkDns(String countryCode) =>
      verifyDnsClean(_port, countryCode);

  @protected
  Future<bool> checkWebRtcNoLeak(String exitIp) => verifyWebRtcNoLeak(exitIp);

  @protected
  Future<RouteEvidence> readRoute() =>
      readRouteEvidence(ref.read(patchClashConfigProvider).tun.device, _port);

  @protected
  Future<bool> checkTraffic() => verifyTunnelTraffic(
    ref.read(coreHandlerProvider).getConnectionsWith<bool>,
  );

  @protected
  Future<bool> readUdpBlock() => ref.read(coreHandlerProvider).webRtcUdpBlocked;

  Future<void> _waitForUdpBlock(bool enabled) async {
    final elapsed = Stopwatch()..start();
    while (true) {
      if (enabled) {
        _checkNetwork();
      } else if (!ref.mounted || !_running) {
        return;
      }
      if (await readUdpBlock() == enabled) return;
      if (elapsed.elapsed.inSeconds >= 5) throw SetupIssue.webRtc;
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
  }

  Future<void> configure() => _begin(openChrome: false);

  Future<void> launchChrome() => _begin(openChrome: true);

  Future<void> _begin({required bool openChrome}) {
    final ready = state.phase == SessionPhase.ready;
    if (state.phase != SessionPhase.idle && !(ready && openChrome)) {
      return _work ?? Future<void>.value();
    }
    _monitor?.cancel();
    _cancelled = false;
    _closing = null;
    return _work = _start(openChrome: openChrome, ready: ready);
  }

  void _check() {
    if (_cancelled || !ref.mounted) throw SetupIssue.changed;
  }

  void _checkNetwork() {
    _check();
    if (!_unchanged) throw SetupIssue.changed;
  }

  Future<void> _start({required bool openChrome, required bool ready}) async {
    state = LocationState(ready ? SessionPhase.checking : SessionPhase.network);
    var networkReady = ready;
    var issue = SetupIssue.proxy;
    try {
      if (ref.read(safeModeProvider) || !_running) throw SetupIssue.stopped;
      String? executable;
      if (openChrome) {
        issue = SetupIssue.browser;
        executable = await chromePath();
        _check();
        if (executable == null) throw SetupIssue.browser;
      }
      issue = SetupIssue.proxy;
      if (!ready) {
        await _configure();
      } else {
        _checkNetwork();
        await _verifyRoute();
      }
      _checkNetwork();
      issue = SetupIssue.webRtc;
      await _waitForUdpBlock(true);
      _checkNetwork();
      issue = SetupIssue.probe;
      if (!await checkTraffic()) throw SetupIssue.probe;
      _checkNetwork();
      GeoTarget? target;
      if (!ready) {
        await flushDns();
        _checkNetwork();
        issue = SetupIssue.location;
        target = await lookupTarget();
        _checkNetwork();
        issue = SetupIssue.webRtc;
        if (!await checkWebRtcNoLeak(target.ip)) throw SetupIssue.webRtc;
        _checkNetwork();
        issue = SetupIssue.dnsLeak;
        if (!await checkDns(target.country)) throw SetupIssue.dnsLeak;
        _checkNetwork();
        issue = SetupIssue.timezone;
        await systemTimezone.apply(target.zone);
        _checkNetwork();
        issue = SetupIssue.environment;
        await environment.sync(_port);
        _checkNetwork();
      }
      networkReady = true;
      if (executable == null) {
        _ready();
        return;
      }
      state = const LocationState(SessionPhase.checking);
      issue = SetupIssue.location;
      final resolvedTarget = target ?? await lookupTarget();
      _checkNetwork();
      final lookup = _lookup = ExitLookup(_port);
      issue = SetupIssue.browserCheck;
      await _openChrome(executable, resolvedTarget, lookup);
    } catch (error) {
      if (error is SetupIssue) issue = error;
      if (error is WebRtcCheckFailure) issue = SetupIssue.webRtc;
      if (!_cancelled &&
          ref.mounted &&
          networkReady &&
          _unchanged &&
          (error is WebRtcCheckFailure ||
              {
                SetupIssue.browser,
                SetupIssue.browserCheck,
                SetupIssue.location,
              }.contains(issue))) {
        _ready(issue);
        return;
      }
      await _finish(_cancelled ? null : issue);
    }
  }

  Future<void> _configure() async {
    _check();
    if (!_running) throw SetupIssue.stopped;
    final clash = ref.read(patchClashConfigProvider);
    final network = ref.read(networkSettingProvider);
    _node = _selection;
    if (_node!.isEmpty ||
        {'DIRECT', 'GLOBAL', 'REJECT', 'REJECT-DROP', 'PASS'}.contains(_node)) {
      throw SetupIssue.node;
    }
    if (network.authentication.credentials.isNotEmpty) {
      throw SetupIssue.conflict;
    }
    _port = clash.mixedPort;
    if (_port <= 0 || _port > 65535) throw SetupIssue.proxy;
    final previousLogs = ref.read(logsProvider).list.toSet();
    ref.read(aiNetworkOverrideProvider.notifier).begin(clash, network);
    ref
        .read(networkSettingProvider.notifier)
        .update((s) => s.copyWith(systemProxy: true, pacMode: false));
    ref
        .read(patchClashConfigProvider.notifier)
        .update(
          (s) =>
              s.copyWith(mode: Mode.global, tun: s.tun.copyWith(enable: true)),
        );
    // A manual proxy that is already enabled won't trigger ProxyManager again.
    if (network.systemProxy && !network.pacMode) {
      await _applyProxy();
    } else {
      ref.read(proxyStateProvider);
      await proxyQueue?.settled;
    }
    final timeout = Stopwatch()..start();
    while (true) {
      _check();
      if (!_running) throw SetupIssue.stopped;
      if (!ref.read(patchClashConfigProvider).tun.enable) {
        throw SetupIssue.permission;
      }
      final error = ref
          .read(logsProvider)
          .list
          .where(
            (log) =>
                !previousLogs.contains(log) &&
                log.payload.contains('Start TUN listening error:'),
          )
          .lastOrNull;
      if (error != null) {
        _tunError = error.payload;
        throw SetupIssue.route;
      }
      if (ref.read(authorizedTunEnableProvider) ==
          TunAuthorizationState.authorized) {
        break;
      }
      if (timeout.elapsed.inSeconds > 90) throw SetupIssue.permission;
      await Future<void>.delayed(const Duration(milliseconds: 450));
    }
    if (!await applyCoreProfile()) throw SetupIssue.route;
    await _verifyRoute();
  }

  String _tunError = '';

  Future<void> _applyProxy() async {
    _checkNetwork();
    final proxy = ref.read(proxyStateProvider);
    if (!proxy.isStart ||
        !proxy.systemProxy ||
        proxy.port != _port ||
        proxy.pacScript != null) {
      throw SetupIssue.changed;
    }
    await proxyQueue?.apply(proxy);
  }

  Future<void> _verifyRoute() async {
    final timeout = Stopwatch()..start();
    var retried = false;
    while (true) {
      _checkNetwork();
      final current = await readRoute();
      _checkNetwork();
      final applied = await proxyQueue?.settled;
      _checkNetwork();
      if ((!current.proxy || applied != true) && !retried) {
        retried = true;
        await _applyProxy();
        continue;
      }
      if (applied != true) throw SetupIssue.proxy;
      if (current.proxy && current.tunnel) return;
      if (timeout.elapsed.inSeconds >= 20) {
        throw current.proxy ? SetupIssue.route : SetupIssue.proxy;
      }
      await Future<void>.delayed(const Duration(milliseconds: 450));
    }
  }

  Future<void> _openChrome(
    String executable,
    GeoTarget target,
    ExitLookup lookup,
  ) async {
    final browser = _browser = await LocationBrowser.launch(
      executable,
      target,
      _port,
      beforeOpen: () async {
        _checkNetwork();
        if (target.ip != await lookup.exitIp()) throw SetupIssue.changed;
        _checkNetwork();
      },
    );
    _checkNetwork();
    state = const LocationState(SessionPhase.active);
    unawaited(
      browser.exited.then((_) {
        if (ref.mounted && _browser == browser && !_cancelled) {
          _browser = null;
          _ready(
            browser.cleanupFailed
                ? SetupIssue.cleanup
                : browser.failed
                ? SetupIssue.browserCheck
                : null,
          );
        }
      }),
    );
    _watch(target: target, lookup: lookup);
  }

  void _ready([SetupIssue? issue]) {
    _lookup?.close();
    _lookup = null;
    state = LocationState(SessionPhase.ready, issue: issue);
    _watch();
  }

  void _watch({GeoTarget? target, ExitLookup? lookup}) {
    _monitor?.cancel();
    _monitor = Timer.periodic(const Duration(seconds: 2), (timer) {
      if (!_unchanged) {
        unawaited(_finish(SetupIssue.changed));
      } else if (timer.tick % 15 == 0 && target != null && lookup != null) {
        unawaited(_recheck(target, lookup));
      }
    });
  }

  Future<void> _recheck(GeoTarget target, ExitLookup lookup) async {
    String? ip;
    try {
      ip = await lookup.exitIp();
    } catch (_) {}
    if (ref.mounted && _lookup == lookup && !_cancelled && ip != target.ip) {
      await _finish(ip == null ? SetupIssue.location : SetupIssue.changed);
    }
  }

  Future<void> stop() async {
    if (state.phase == SessionPhase.idle) return;
    _cancelled = true;
    state = const LocationState(SessionPhase.closing);
    _monitor?.cancel();
    _lookup?.close();
    await _work;
    await _finish(null);
  }

  Future<void> _finish(SetupIssue? issue) => _closing ??= _restore(issue);

  Future<void> _restore(SetupIssue? issue) async {
    _cancelled = true;
    _monitor?.cancel();
    _lookup?.close();
    _lookup = null;
    final browser = _browser;
    _browser = null;
    if (ref.mounted) state = const LocationState(SessionPhase.closing);
    final baseline = ref.mounted ? ref.read(aiNetworkOverrideProvider) : null;
    if (baseline != null) {
      ref.read(patchClashConfigProvider.notifier).update(baseline.restoreClash);
      ref.read(networkSettingProvider.notifier).update(baseline.restoreNetwork);
      ref.read(aiNetworkOverrideProvider.notifier).finish();
      // Flush the lazy provider so the restore is enqueued before awaiting it.
      ref.read(proxyStateProvider);
    }
    try {
      await Future.wait([
        if (browser != null) browser.close(),
        environment.restore(),
        systemTimezone.restore(),
        if (baseline != null) _waitForUdpBlock(false),
        if (baseline != null && _running)
          applyCoreProfile().then((applied) {
            if (!applied) issue ??= SetupIssue.restore;
          }),
      ]);
      unawaited(flushDns().catchError((Object _) {}));
      if (browser?.cleanupFailed ?? false) issue = SetupIssue.cleanup;
      if (baseline != null && await proxyQueue?.settled == false) {
        issue = SetupIssue.restore;
      }
    } catch (error) {
      issue = error is SetupIssue && issue == null ? error : SetupIssue.restore;
    }
    if (ref.mounted) {
      state = LocationState(
        SessionPhase.idle,
        issue: issue,
        port: _port,
        detail: issue == SetupIssue.route ? _tunError : '',
      );
    }
    _tunError = '';
  }
}
