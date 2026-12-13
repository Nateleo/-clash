import 'dart:async';

import 'package:dio/dio.dart';
import 'package:fl_clash/common/request.dart';
import 'package:fl_clash/providers/ai_network_override.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'claude_env_models.dart';
import 'claude_local_env.dart';
import 'claude_network_probes.dart';
import 'claude_region_policy.dart';
import 'claude_risk_engine.dart';
import 'claude_stun_probe.dart';

class ClaudeEnvNotifier extends Notifier<ClaudeEnvState> {
  CancelToken? _scanCancel;
  CancelToken? _udpCancel;

  @override
  ClaudeEnvState build() {
    ref.onDispose(() {
      _scanCancel?.cancel();
      _udpCancel?.cancel();
    });
    ref.listen(aiNetworkOverrideProvider, (_, next) {
      if (next == null) return;
      _udpCancel?.cancel();
      if (state.webRtcLeak.state == ProbeLoadState.idle) return;
      final clean = state.copyWith(webRtcLeak: const WebRtcLeakResult());
      state = clean.copyWith(assessment: _recomputeAssessment(clean));
    });
    return const ClaudeEnvState();
  }

  Dio get _dio => request.dio;

  Future<void> runFullScan() async {
    _scanCancel?.cancel();
    _udpCancel?.cancel();
    final cancelToken = CancelToken();
    _scanCancel = cancelToken;
    final epoch = state.scanEpoch + 1;

    state = state.copyWith(
      isScanning: true,
      hasScanned: true,
      scanEpoch: epoch,
      clearError: true,
      siteExit: const ExitEndpointSlot(state: ProbeLoadState.loading),
      cloudflareExit: const ExitEndpointSlot(state: ProbeLoadState.loading),
      claudeExit: const ExitEndpointSlot(state: ProbeLoadState.loading),
      availability: const ClaudeAvailabilityResult(isLoading: true),
      dnsLeak: const DnsLeakResult(state: ProbeLoadState.loading),
      webRtcLeak: const WebRtcLeakResult(),
      statusBoard: state.statusBoard.components.isEmpty
          ? const ClaudeStatusBoardResult(isLoading: true)
          : state.statusBoard,
    );

    final ipInfoCache = <String, Future<ExitIpInfo?>>{};
    Future<ExitIpInfo?> resolveInfo(String ip) {
      return ipInfoCache.putIfAbsent(
        ip,
        () => lookupDetailedIpInfo(_dio, ip, cancelToken: cancelToken),
      );
    }

    final siteFuture = _loadSiteExit(epoch, cancelToken, resolveInfo);
    final cfFuture = _loadTraceSlot(
      epoch,
      'https://www.cloudflare.com/cdn-cgi/trace',
      cancelToken,
      resolveInfo,
      (slot) => state = state.copyWith(cloudflareExit: slot),
    );
    final claudeFuture = _loadTraceSlot(
      epoch,
      'https://claude.ai/cdn-cgi/trace',
      cancelToken,
      resolveInfo,
      (slot) => state = state.copyWith(claudeExit: slot),
    );
    final availFuture = _loadAvailability(epoch, cancelToken);
    final statusFuture = _loadStatusBoard(epoch, cancelToken);
    await Future.wait([siteFuture, cfFuture, claudeFuture]);
    if (state.scanEpoch != epoch) {
      return;
    }

    final primary = state.primaryExitInfo;
    final localFuture = _loadLocalEnv(epoch, primary);
    final dnsFuture = _loadDnsLeak(
      epoch,
      cancelToken,
      primary?.countryCode,
      deepScan: false,
    );

    await Future.wait([availFuture, statusFuture, localFuture, dnsFuture]);
    if (state.scanEpoch != epoch) {
      return;
    }

    state = state.copyWith(
      isScanning: false,
      assessment: _recomputeAssessment(state),
    );
  }

  Future<void> _loadSiteExit(
    int epoch,
    CancelToken cancelToken,
    Future<ExitIpInfo?> Function(String ip) resolveInfo,
  ) async {
    final ip = await fetchGeneralExitIpv4(_dio, cancelToken: cancelToken);
    if (state.scanEpoch != epoch) {
      return;
    }
    if (ip == null) {
      state = state.copyWith(
        siteExit: const ExitEndpointSlot(state: ProbeLoadState.unavailable),
      );
      return;
    }
    final info = await resolveInfo(ip);
    if (state.scanEpoch != epoch) {
      return;
    }
    state = state.copyWith(
      siteExit: ExitEndpointSlot(
        state: ProbeLoadState.ready,
        info: info ?? ExitIpInfo(ip: ip),
      ),
    );
    _updateAssessmentIfCurrent(epoch);
  }

  Future<void> _loadTraceSlot(
    int epoch,
    String traceUrl,
    CancelToken cancelToken,
    Future<ExitIpInfo?> Function(String ip) resolveInfo,
    void Function(ExitEndpointSlot slot) assign,
  ) async {
    final ip = await fetchTraceExitIp(_dio, traceUrl, cancelToken: cancelToken);
    if (state.scanEpoch != epoch) {
      return;
    }
    if (ip == null) {
      assign(const ExitEndpointSlot(state: ProbeLoadState.unavailable));
      return;
    }
    final info = await resolveInfo(ip);
    if (state.scanEpoch != epoch) {
      return;
    }
    assign(
      ExitEndpointSlot(
        state: ProbeLoadState.ready,
        info: info ?? ExitIpInfo(ip: ip),
      ),
    );
    _updateAssessmentIfCurrent(epoch);
  }

  Future<void> _loadAvailability(int epoch, CancelToken cancelToken) async {
    final result = await probeClaudeAvailability(
      _dio,
      cancelToken: cancelToken,
    );
    if (state.scanEpoch != epoch) {
      return;
    }
    state = state.copyWith(availability: result);
  }

  Future<void> _loadStatusBoard(int epoch, CancelToken cancelToken) async {
    final board = await fetchClaudeStatusBoard(_dio, cancelToken: cancelToken);
    if (state.scanEpoch != epoch) {
      return;
    }
    state = state.copyWith(statusBoard: board);
  }

  Future<void> _loadLocalEnv(int epoch, ExitIpInfo? primary) async {
    final env = await collectLocalEnvironment(primaryExit: primary);
    if (state.scanEpoch != epoch) {
      return;
    }
    state = state.copyWith(localEnv: env);
    _updateAssessmentIfCurrent(epoch);
  }

  Future<void> _loadDnsLeak(
    int epoch,
    CancelToken cancelToken,
    String? expectedCountry, {
    required bool deepScan,
  }) async {
    final result = await probeDnsLeak(
      _dio,
      expectedCountryCode: expectedCountry,
      deepScan: deepScan,
      cancelToken: cancelToken,
    );
    if (state.scanEpoch != epoch) {
      return;
    }
    state = state.copyWith(dnsLeak: result);
    _updateAssessmentIfCurrent(epoch);
  }

  Future<void> _loadWebRtc(
    int epoch,
    CancelToken cancelToken,
    Future<ExitIpInfo?> Function(String ip) resolveInfo, {
    required bool deepScan,
  }) async {
    final probe = await probeWebRtcStun(
      deepScan: deepScan,
      cancelled: () => cancelToken.isCancelled,
    );
    if (cancelToken.isCancelled || state.scanEpoch != epoch) {
      return;
    }
    if (probe.unavailable) {
      state = state.copyWith(
        webRtcLeak: WebRtcLeakResult(
          state: ProbeLoadState.unavailable,
          attempts: probe.attempts,
          deepScan: deepScan,
        ),
      );
      _updateAssessmentIfCurrent(epoch);
      return;
    }
    String? primaryCountry;
    String? primaryCountryName;
    if (probe.ips.isNotEmpty) {
      final info = await resolveInfo(probe.ips.first);
      primaryCountry = info?.countryCode;
      primaryCountryName = info?.countryName;
    }
    if (cancelToken.isCancelled || state.scanEpoch != epoch) {
      return;
    }
    final siteIp = state.siteExit.info?.ip ?? state.primaryExitInfo?.ip;
    final leaked = siteIp != null && probe.ips.any((ip) => ip != siteIp);
    final restricted =
        primaryCountry != null &&
        isClaudeRegionSupported(primaryCountry) == false;
    state = state.copyWith(
      webRtcLeak: WebRtcLeakResult(
        state: ProbeLoadState.ready,
        leaked: leaked,
        leakedToRestricted: leaked && restricted,
        ips: probe.ips,
        primaryCountryCode: primaryCountry,
        primaryCountryName: primaryCountryName,
        attempts: probe.attempts,
        deepScan: deepScan,
      ),
    );
    _updateAssessmentIfCurrent(epoch);
  }

  Future<void> refreshAvailability() async {
    state = state.copyWith(
      availability: const ClaudeAvailabilityResult(isLoading: true),
    );
    final result = await probeClaudeAvailability(_dio);
    state = state.copyWith(availability: result);
  }

  Future<void> refreshStatusBoard() async {
    state = state.copyWith(
      statusBoard: const ClaudeStatusBoardResult(isLoading: true),
    );
    final board = await fetchClaudeStatusBoard(_dio);
    state = state.copyWith(statusBoard: board);
  }

  Future<void> runDnsCheck({bool deepScan = true}) async {
    final epoch = state.scanEpoch;
    state = state.copyWith(
      dnsLeak: DnsLeakResult(state: ProbeLoadState.loading, deepScan: deepScan),
    );
    final cancelToken = CancelToken();
    await _loadDnsLeak(
      epoch,
      cancelToken,
      state.primaryExitInfo?.countryCode,
      deepScan: deepScan,
    );
  }

  Future<void> runWebRtcCheck({bool deepScan = true}) async {
    if (ref.read(aiNetworkOverrideProvider) != null) return;
    final epoch = state.scanEpoch;
    state = state.copyWith(
      webRtcLeak: WebRtcLeakResult(
        state: ProbeLoadState.loading,
        deepScan: deepScan,
      ),
    );
    _udpCancel?.cancel();
    final cancelToken = _udpCancel = CancelToken();
    await _loadWebRtc(
      epoch,
      cancelToken,
      (ip) => lookupDetailedIpInfo(_dio, ip, cancelToken: cancelToken),
      deepScan: deepScan,
    );
  }

  void setHideIp(bool value) {
    state = state.copyWith(hideIp: value);
  }

  void setIncludeLocalEnvironment(bool value) {
    final next = state.copyWith(includeLocalEnvironment: value);
    state = next.copyWith(assessment: _recomputeAssessment(next));
  }

  void markPopupShown(int epoch) {
    state = state.copyWith(lastPopupScanEpoch: epoch);
  }

  void _updateAssessmentIfCurrent(int epoch) {
    if (state.scanEpoch != epoch) {
      return;
    }
    state = state.copyWith(assessment: _recomputeAssessment(state));
  }

  ClaudeRiskAssessment _recomputeAssessment(ClaudeEnvState s) {
    return evaluateClaudeRisk(
      primaryExit: s.primaryExitInfo,
      dnsLeak: s.dnsLeak,
      webRtcLeak: s.webRtcLeak,
      localEnv: s.localEnv,
      includeLocalEnvironment: s.includeLocalEnvironment,
    );
  }
}

final claudeEnvProvider = NotifierProvider<ClaudeEnvNotifier, ClaudeEnvState>(
  ClaudeEnvNotifier.new,
);
