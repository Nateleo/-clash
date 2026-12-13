import 'dart:async';

import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/ai_network_override.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/core.dart';
import 'package:fl_clash/providers/state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'browser_pipe.dart';
import 'geo_target.dart';
import 'location_browser.dart';
import 'network_check.dart';

enum SessionPhase { idle, network, locating, ready, checking, active, closing }

class LocationState {
  const LocationState(
    this.phase, {
    this.issue,
    this.detail = '',
    this.summary = '',
  });
  final SessionPhase phase;
  final SetupIssue? issue;
  final String detail;
  final String summary;
}

final locationControllerProvider =
    NotifierProvider<LocationController, LocationState>(LocationController.new);

class LocationController extends Notifier<LocationState> {
  LocationBrowser? _browser;
  Timer? _monitor;
  ExitLookup? _lookup;
  GeoTarget? _target;
  String? _node;
  int? _port;
  bool _cancelled = false;
  Future<void>? _work;
  Future<void>? _closing;

  @override
  LocationState build() {
    ref.onDispose(() {
      _cancelled = true;
      _monitor?.cancel();
      _lookup?.close();
      unawaited(_browser?.close());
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

  Future<void> configure() => _begin(openChrome: false);

  Future<void> launchChrome() {
    if (state.phase == SessionPhase.ready) {
      _monitor?.cancel();
      return _work = _resume();
    }
    return _begin(openChrome: true);
  }

  Future<void> _begin({required bool openChrome}) {
    if (state.phase != SessionPhase.idle) return _work ?? Future<void>.value();
    _cancelled = false;
    _closing = null;
    return _work = _start(openChrome);
  }

  void _check() {
    if (_cancelled || !ref.mounted) throw SetupIssue.changed;
  }

  Future<void> _start(bool openChrome) async {
    state = const LocationState(SessionPhase.network);
    var issue = SetupIssue.proxy;
    String detail = '';
    try {
      if (ref.read(safeModeProvider) || !_running) throw SetupIssue.stopped;
      final executable = await findChrome();
      _check();
      if (executable == null) throw SetupIssue.browser;
      final clash = ref.read(patchClashConfigProvider);
      final network = ref.read(networkSettingProvider);
      final node = _selection;
      if (node.isEmpty ||
          {
            'DIRECT',
            'GLOBAL',
            'REJECT',
            'REJECT-DROP',
            'PASS',
          }.contains(node)) {
        throw SetupIssue.node;
      }
      if (network.authentication.credentials.isNotEmpty) {
        throw SetupIssue.conflict;
      }
      final port = clash.mixedPort;
      final evidence = await readRouteEvidence(clash.tun.device, port);
      _check();
      if (!network.systemProxy && evidence.busy) throw SetupIssue.conflict;
      if (!_running ||
          node != _selection ||
          clash != ref.read(patchClashConfigProvider) ||
          network != ref.read(networkSettingProvider)) {
        throw SetupIssue.changed;
      }
      _node = node;
      _port = port;
      final previousLogs = ref.read(logsProvider).list.toSet();
      ref.read(aiNetworkOverrideProvider.notifier).begin(clash, network);
      ref
          .read(networkSettingProvider.notifier)
          .update((s) => s.copyWith(systemProxy: true, pacMode: false));
      ref
          .read(patchClashConfigProvider.notifier)
          .update(
            (s) => s.copyWith(
              mode: Mode.global,
              tun: s.tun.copyWith(enable: true),
            ),
          );
      issue = SetupIssue.route;
      final timeout = Stopwatch()..start();
      while (true) {
        await Future<void>.delayed(const Duration(milliseconds: 450));
        _check();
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
          detail = error.payload;
          throw SetupIssue.route;
        }
        final authorized =
            ref.read(authorizedTunEnableProvider) ==
            TunAuthorizationState.authorized;
        if (!authorized) {
          if (timeout.elapsed.inSeconds > 90) throw SetupIssue.permission;
          continue;
        }
        final current = await readRouteEvidence(clash.tun.device, port);
        _check();
        if (current.proxy && current.tunnel && _unchanged) break;
        if (timeout.elapsed.inSeconds > 20) {
          if (!current.proxy) throw SetupIssue.proxy;
          if (!current.tunnel) throw SetupIssue.route;
          throw SetupIssue.changed;
        }
      }
      issue = SetupIssue.probe;
      final core = ref.read(coreHandlerProvider);
      if (!await verifyTunnelTraffic(core.getConnectionsWith<bool>)) {
        throw issue;
      }
      _check();
      if (!_unchanged) throw SetupIssue.changed;
      state = const LocationState(SessionPhase.locating);
      issue = SetupIssue.location;
      final lookup = _lookup = ExitLookup(port);
      final target = await lookup.target();
      _check();
      if (!_unchanged) throw SetupIssue.changed;
      _target = target;
      if (openChrome) {
        issue = SetupIssue.browserCheck;
        await _openChrome(executable, target, lookup, port);
      } else {
        state = LocationState(
          SessionPhase.ready,
          summary: '${target.city} · ${target.zone}',
        );
      }
      _watch(target, lookup);
      return;
    } catch (error) {
      if (error is SetupIssue) issue = error;
    }
    await _finish(_cancelled ? null : issue, detail: detail);
  }

  Future<void> _resume() async {
    state = const LocationState(SessionPhase.checking);
    try {
      _check();
      if (!_unchanged) throw SetupIssue.changed;
      final executable = await findChrome();
      if (executable == null) throw SetupIssue.browser;
      _check();
      final port = _port!;
      final target = _target!;
      final lookup = _lookup!;
      final settings = ref.read(patchClashConfigProvider);
      final route = await readRouteEvidence(settings.tun.device, port);
      _check();
      if (!route.proxy) throw SetupIssue.proxy;
      if (!route.tunnel) throw SetupIssue.route;
      final core = ref.read(coreHandlerProvider);
      if (!await verifyTunnelTraffic(core.getConnectionsWith<bool>)) {
        throw SetupIssue.probe;
      }
      _check();
      if (!_unchanged || await lookup.exitIp() != target.ip) {
        throw SetupIssue.changed;
      }
      _check();
      await _openChrome(executable, target, lookup, port);
      _watch(target, lookup);
    } catch (error) {
      await _finish(
        _cancelled
            ? null
            : error is SetupIssue
            ? error
            : SetupIssue.browserCheck,
      );
    }
  }

  Future<void> _openChrome(
    String executable,
    GeoTarget target,
    ExitLookup lookup,
    int port,
  ) async {
    state = const LocationState(SessionPhase.checking);
    final browser = _browser = await LocationBrowser.launch(
      executable,
      target,
      port,
      beforeOpen: () async {
        _check();
        if (!_unchanged || target.ip != await lookup.exitIp()) {
          throw SetupIssue.changed;
        }
        _check();
        if (!_unchanged) throw SetupIssue.changed;
      },
    );
    _check();
    if (!_unchanged) throw SetupIssue.changed;
    final offset = browser.offsetMinutes;
    final minute = (offset.abs() % 60).toString().padLeft(2, '0');
    final utc = "UTC${offset < 0 ? '-' : '+'}${offset.abs() ~/ 60}:$minute";
    state = LocationState(
      SessionPhase.active,
      summary: '${target.city} · ${target.zone} · $utc · ${browser.locale}',
    );
    unawaited(
      browser.exited.then((_) async {
        if (ref.mounted && _browser == browser && !_cancelled) {
          await _finish(browser.failed ? SetupIssue.browserCheck : null);
        }
      }),
    );
  }

  void _watch(GeoTarget target, ExitLookup lookup) {
    _monitor = Timer.periodic(const Duration(seconds: 2), (timer) {
      if (!_unchanged) {
        unawaited(_finish(SetupIssue.changed));
      } else if (timer.tick % 15 == 0) {
        unawaited(_recheck(target, lookup));
      }
    });
  }

  Future<void> _recheck(GeoTarget target, ExitLookup lookup) async {
    String? ip;
    try {
      ip = await lookup.exitIp();
    } catch (_) {}
    if (ref.mounted &&
        _lookup == lookup &&
        state.phase != SessionPhase.checking &&
        !_cancelled &&
        ip != target.ip) {
      await _finish(ip == null ? SetupIssue.location : SetupIssue.changed);
    }
  }

  Future<void> stop() async {
    if (state.phase == SessionPhase.idle) return;
    final starting = state.phase != SessionPhase.active;
    _cancelled = true;
    state = const LocationState(SessionPhase.closing);
    _monitor?.cancel();
    _lookup?.close();
    if (starting) await _work;
    await _finish(null);
  }

  Future<void> _finish(SetupIssue? issue, {String detail = ''}) =>
      _closing ??= _restore(issue, detail);

  Future<void> _restore(SetupIssue? issue, String detail) async {
    _cancelled = true;
    _monitor?.cancel();
    _lookup?.close();
    _lookup = null;
    _target = null;
    final browser = _browser;
    _browser = null;
    if (ref.mounted) state = const LocationState(SessionPhase.closing);
    try {
      await browser?.close();
      if (browser?.cleanupFailed ?? false) issue = SetupIssue.cleanup;
    } catch (_) {
      issue = SetupIssue.cleanup;
    }
    if (!ref.mounted) return;
    final baseline = ref.read(aiNetworkOverrideProvider);
    if (baseline != null) {
      ref.read(patchClashConfigProvider.notifier).update(baseline.restoreClash);
      ref.read(networkSettingProvider.notifier).update(baseline.restoreNetwork);
      ref.read(aiNetworkOverrideProvider.notifier).finish();
    }
    state = LocationState(SessionPhase.idle, issue: issue, detail: detail);
  }
}
