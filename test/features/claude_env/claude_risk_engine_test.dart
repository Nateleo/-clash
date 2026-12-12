import 'package:fl_clash/features/claude_env/claude_env_models.dart';
import 'package:fl_clash/features/claude_env/claude_risk_engine.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const cleanUsExit = ExitIpInfo(
    ip: '38.34.16.189',
    countryCode: 'US',
    countryName: '美国',
    city: 'Los Angeles',
    timezone: 'America/Los_Angeles',
    asn: 'AS174',
    organization: 'Cogent Communications, LLC',
    isDatacenter: false,
    isVpn: false,
    isProxy: false,
    isTor: false,
    isCrawler: false,
    isAbuser: false,
  );

  const cleanDns = DnsLeakResult(
    state: ProbeLoadState.ready,
    leaked: false,
    servers: [DnsServerEntry(ip: '172.253.244.154', countryCode: 'US')],
  );

  const cleanWebRtc = WebRtcLeakResult(
    state: ProbeLoadState.ready,
    leaked: false,
    ips: ['38.34.16.189'],
    primaryCountryCode: 'US',
  );

  const cleanLocalEnv = LocalEnvironmentInfo(
    collected: true,
    cnBrowserOrWebView: false,
    cnDeviceBrand: false,
    fontInference: FontRegionInference(available: true, restrictedHint: false),
    simplifiedChineseLocale: false,
    locales: ['en-US'],
    languageConsistent: true,
    emojiFlagRendered: true,
    timezoneName: 'America/Los_Angeles',
    timezoneOffsetMinutes: -480,
    timezoneConsistent: true,
    timezoneInRestrictedRegion: false,
  );

  test(
    'clean supported exit without leaks scores 0 and permits Claude popup',
    () {
      final res = evaluateClaudeRisk(
        primaryExit: cleanUsExit,
        dnsLeak: cleanDns,
        webRtcLeak: cleanWebRtc,
        localEnv: cleanLocalEnv,
        includeLocalEnvironment: true,
      );
      expect(res.score, 0);
      expect(res.grade, ClaudeRiskGrade.aPlus);
      expect(res.regionRestricted, isFalse);
      expect(res.determined, isTrue);
      expect(res.canUseClaude, isTrue);
      expect(res.factors.first.kind, ClaudeRiskFactorKind.clear);
    },
  );

  test('score == 9 permits Claude popup while score == 10 blocks popup', () {
    expect(ClaudeRiskWeights.usableThreshold, 10);
    const score9Env = LocalEnvironmentInfo(
      collected: true,
      timezoneConsistent: false,
      simplifiedChineseLocale: true,
      locales: ['zh-CN'],
      languageConsistent: true,
      fontInference: FontRegionInference(available: true),
    );
    final res9 = evaluateClaudeRisk(
      primaryExit: cleanUsExit,
      dnsLeak: cleanDns,
      webRtcLeak: cleanWebRtc,
      localEnv: score9Env,
      includeLocalEnvironment: true,
    );
    expect(res9.score, 9);
    expect(res9.canUseClaude, isTrue);

    const score10Env = LocalEnvironmentInfo(
      collected: true,
      timezoneConsistent: false,
      languageConsistent: false,
      locales: ['en-GB'],
      fontInference: FontRegionInference(available: true),
    );
    final res10 = evaluateClaudeRisk(
      primaryExit: cleanUsExit,
      dnsLeak: cleanDns,
      webRtcLeak: cleanWebRtc,
      localEnv: score10Env,
      includeLocalEnvironment: true,
    );
    expect(res10.score, 10);
    expect(res10.canUseClaude, isFalse);
  });

  test('unsupported region sets score to 100 and denies Claude popup', () {
    final cnExit = cleanUsExit.copyWith(countryCode: 'CN', countryName: '中国大陆');
    final res = evaluateClaudeRisk(
      primaryExit: cnExit,
      dnsLeak: cleanDns,
      webRtcLeak: cleanWebRtc,
      localEnv: cleanLocalEnv,
      includeLocalEnvironment: true,
    );
    expect(res.score, 100);
    expect(res.grade, ClaudeRiskGrade.f);
    expect(res.regionRestricted, isTrue);
    expect(res.canUseClaude, isFalse);
  });

  test('disabling local environment excludes DNS, WebRTC, and host clues', () {
    const leakyDns = DnsLeakResult(
      state: ProbeLoadState.ready,
      leaked: true,
      leakedToRestricted: true,
    );
    const leakyRtc = WebRtcLeakResult(
      state: ProbeLoadState.ready,
      leaked: true,
      leakedToRestricted: true,
      ips: ['1.2.3.4'],
    );
    const cnHost = LocalEnvironmentInfo(
      collected: true,
      timezoneConsistent: false,
      timezoneInRestrictedRegion: true,
      simplifiedChineseLocale: true,
      languageConsistent: false,
      cnDeviceBrand: true,
      fontInference: FontRegionInference(available: true, restrictedHint: true),
    );

    final withLocal = evaluateClaudeRisk(
      primaryExit: cleanUsExit,
      dnsLeak: leakyDns,
      webRtcLeak: leakyRtc,
      localEnv: cnHost,
      includeLocalEnvironment: true,
    );
    expect(withLocal.score, 95);
    expect(withLocal.canUseClaude, isFalse);

    final withoutLocal = evaluateClaudeRisk(
      primaryExit: cleanUsExit,
      dnsLeak: leakyDns,
      webRtcLeak: leakyRtc,
      localEnv: cnHost,
      includeLocalEnvironment: false,
    );
    expect(withoutLocal.score, 0);
    expect(withoutLocal.canUseClaude, isTrue);
  });

  test('network and abuse flags add expected weights and clamp at 100', () {
    final dirtyExit = cleanUsExit.copyWith(
      isTor: true,
      isVpn: true,
      isProxy: true,
      isDatacenter: true,
      isAbuser: true,
      isCrawler: true,
    );
    final res = evaluateClaudeRisk(
      primaryExit: dirtyExit,
      dnsLeak: cleanDns,
      webRtcLeak: cleanWebRtc,
      localEnv: cleanLocalEnv,
      includeLocalEnvironment: false,
    );
    expect(res.score, 100);
    expect(res.grade, ClaudeRiskGrade.f);
    expect(res.canUseClaude, isFalse);
  });

  test('null primary exit yields undetermined assessment', () {
    final res = evaluateClaudeRisk(
      primaryExit: null,
      dnsLeak: cleanDns,
      webRtcLeak: cleanWebRtc,
      localEnv: cleanLocalEnv,
      includeLocalEnvironment: true,
    );
    expect(res.determined, isFalse);
    expect(res.canUseClaude, isFalse);
  });
}
