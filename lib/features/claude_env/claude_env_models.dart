import 'package:flutter/foundation.dart';

enum ClaudeRiskGrade {
  aPlus('A+', '极低风险', 0xFF1A7F37, 0xFFFFFFFF),
  a('A', '较低风险', 0xFF2DA44E, 0xFF102A15),
  b('B', '低风险', 0xFF94D82D, 0xFF28460D),
  c('C', '风险较高', 0xFFFFD43B, 0xFF4A3500),
  d('D', '风险巨大', 0xFFFF922B, 0xFF5B2100),
  f('F', '极度危险', 0xFFCF222E, 0xFFFFFFFF);

  const ClaudeRiskGrade(
    this.code,
    this.label,
    this.colorValue,
    this.textColorValue,
  );

  final String code;
  final String label;
  final int colorValue;
  final int textColorValue;

  static ClaudeRiskGrade fromScore(int score) {
    if (score <= 8) {
      return ClaudeRiskGrade.aPlus;
    }
    if (score <= 26) {
      return ClaudeRiskGrade.a;
    }
    if (score <= 45) {
      return ClaudeRiskGrade.b;
    }
    if (score <= 65) {
      return ClaudeRiskGrade.c;
    }
    if (score <= 85) {
      return ClaudeRiskGrade.d;
    }
    return ClaudeRiskGrade.f;
  }
}

enum ClaudeRiskFactorKind {
  restricted('地区受限'),
  network('网络属性'),
  abuse('滥用记录'),
  strong('强线索'),
  weak('弱线索'),
  notice('提示'),
  clear('安全');

  const ClaudeRiskFactorKind(this.tagLabel);

  final String tagLabel;
}

@immutable
class ClaudeRiskFactor {
  const ClaudeRiskFactor({
    required this.message,
    required this.kind,
    this.points = 0,
    this.sourceCount,
  });

  final String message;
  final ClaudeRiskFactorKind kind;
  final int points;
  final int? sourceCount;

  @override
  bool operator ==(Object other) =>
      other is ClaudeRiskFactor &&
      other.message == message &&
      other.kind == kind &&
      other.points == points &&
      other.sourceCount == sourceCount;

  @override
  int get hashCode => Object.hash(message, kind, points, sourceCount);
}

@immutable
class ClaudeRiskAssessment {
  const ClaudeRiskAssessment({
    required this.score,
    required this.grade,
    required this.regionRestricted,
    required this.determined,
    required this.includeLocalEnvironment,
    required this.factors,
    required this.summary,
  });

  const ClaudeRiskAssessment.initial()
    : score = 0,
      grade = ClaudeRiskGrade.aPlus,
      regionRestricted = false,
      determined = false,
      includeLocalEnvironment = true,
      factors = const [],
      summary = '点击“重新检测”开始 Claude 环境监测';

  final int score;
  final ClaudeRiskGrade grade;
  final bool regionRestricted;
  final bool determined;
  final bool includeLocalEnvironment;
  final List<ClaudeRiskFactor> factors;
  final String summary;

  bool get canUseClaude => determined && !regionRestricted && score < 10;

  @override
  bool operator ==(Object other) =>
      other is ClaudeRiskAssessment &&
      other.score == score &&
      other.grade == grade &&
      other.regionRestricted == regionRestricted &&
      other.determined == determined &&
      other.includeLocalEnvironment == includeLocalEnvironment &&
      listEquals(other.factors, factors) &&
      other.summary == summary;

  @override
  int get hashCode => Object.hash(
    score,
    grade,
    regionRestricted,
    determined,
    includeLocalEnvironment,
    Object.hashAll(factors),
    summary,
  );
}

enum ProbeLoadState { idle, loading, ready, unavailable }

@immutable
class ExitIpInfo {
  const ExitIpInfo({
    required this.ip,
    this.countryCode,
    this.countryName,
    this.region,
    this.city,
    this.timezone,
    this.timezoneOffsetMinutes,
    this.asn,
    this.organization,
    this.isp,
    this.isDatacenter,
    this.isVpn,
    this.isProxy,
    this.isTor,
    this.isCrawler,
    this.isAbuser,
    this.source,
  });

  final String ip;
  final String? countryCode;
  final String? countryName;
  final String? region;
  final String? city;
  final String? timezone;
  final int? timezoneOffsetMinutes;
  final String? asn;
  final String? organization;
  final String? isp;
  final bool? isDatacenter;
  final bool? isVpn;
  final bool? isProxy;
  final bool? isTor;
  final bool? isCrawler;
  final bool? isAbuser;
  final String? source;

  String get locationText {
    final parts = <String>[
      if (countryName != null && countryName!.isNotEmpty) countryName!,
      if (region != null && region!.isNotEmpty && region != city) region!,
      if (city != null && city!.isNotEmpty) city!,
    ];
    return parts.isEmpty ? '未知归属地' : parts.join(' ');
  }

  ExitIpInfo copyWith({
    String? ip,
    String? countryCode,
    String? countryName,
    String? region,
    String? city,
    String? timezone,
    int? timezoneOffsetMinutes,
    String? asn,
    String? organization,
    String? isp,
    bool? isDatacenter,
    bool? isVpn,
    bool? isProxy,
    bool? isTor,
    bool? isCrawler,
    bool? isAbuser,
    String? source,
  }) {
    return ExitIpInfo(
      ip: ip ?? this.ip,
      countryCode: countryCode ?? this.countryCode,
      countryName: countryName ?? this.countryName,
      region: region ?? this.region,
      city: city ?? this.city,
      timezone: timezone ?? this.timezone,
      timezoneOffsetMinutes:
          timezoneOffsetMinutes ?? this.timezoneOffsetMinutes,
      asn: asn ?? this.asn,
      organization: organization ?? this.organization,
      isp: isp ?? this.isp,
      isDatacenter: isDatacenter ?? this.isDatacenter,
      isVpn: isVpn ?? this.isVpn,
      isProxy: isProxy ?? this.isProxy,
      isTor: isTor ?? this.isTor,
      isCrawler: isCrawler ?? this.isCrawler,
      isAbuser: isAbuser ?? this.isAbuser,
      source: source ?? this.source,
    );
  }
}

@immutable
class ExitEndpointSlot {
  const ExitEndpointSlot({this.state = ProbeLoadState.idle, this.info});

  final ProbeLoadState state;
  final ExitIpInfo? info;
}

@immutable
class ClaudeAvailabilityResult {
  const ClaudeAvailabilityResult({
    this.isLoading = false,
    this.claudeRttMs,
    this.claudeReachable,
    this.anthropicRttMs,
    this.anthropicReachable,
    this.serviceStatusIndicator,
    this.serviceStatusDescription,
  });

  final bool isLoading;
  final int? claudeRttMs;
  final bool? claudeReachable;
  final int? anthropicRttMs;
  final bool? anthropicReachable;
  final String? serviceStatusIndicator;
  final String? serviceStatusDescription;
}

@immutable
class DnsServerEntry {
  const DnsServerEntry({
    required this.ip,
    this.countryCode,
    this.countryName,
    this.isp,
  });

  final String ip;
  final String? countryCode;
  final String? countryName;
  final String? isp;
}

@immutable
class DnsLeakResult {
  const DnsLeakResult({
    this.state = ProbeLoadState.idle,
    this.leaked = false,
    this.leakedToRestricted = false,
    this.servers = const [],
    this.deepScan = false,
  });

  final ProbeLoadState state;
  final bool leaked;
  final bool leakedToRestricted;
  final List<DnsServerEntry> servers;
  final bool deepScan;
}

@immutable
class WebRtcAttempt {
  const WebRtcAttempt({
    required this.service,
    required this.outcome,
    this.ips = const [],
  });

  final String service;
  final String outcome;
  final List<String> ips;
}

@immutable
class WebRtcLeakResult {
  const WebRtcLeakResult({
    this.state = ProbeLoadState.idle,
    this.leaked = false,
    this.leakedToRestricted = false,
    this.ips = const [],
    this.primaryCountryCode,
    this.primaryCountryName,
    this.attempts = const [],
    this.deepScan = false,
  });

  final ProbeLoadState state;
  final bool leaked;
  final bool leakedToRestricted;
  final List<String> ips;
  final String? primaryCountryCode;
  final String? primaryCountryName;
  final List<WebRtcAttempt> attempts;
  final bool deepScan;
}

@immutable
class FontRegionInference {
  const FontRegionInference({
    this.available = false,
    this.matchedFonts = const [],
    this.topRegionCode,
    this.topRegionName,
    this.restrictedHint = false,
    this.ambiguous = false,
    this.consistentWithIp,
  });

  final bool available;
  final List<String> matchedFonts;
  final String? topRegionCode;
  final String? topRegionName;
  final bool restrictedHint;
  final bool ambiguous;
  final bool? consistentWithIp;
}

@immutable
class LocalEnvironmentInfo {
  const LocalEnvironmentInfo({
    this.collected = false,
    this.cnBrowserOrWebView = false,
    this.cnDeviceBrand = false,
    this.deviceBrandLabel,
    this.fontInference = const FontRegionInference(),
    this.simplifiedChineseLocale = false,
    this.locales = const [],
    this.languageConsistent,
    this.emojiFlagRendered = true,
    this.timezoneName = '',
    this.timezoneOffsetMinutes = 0,
    this.timezoneConsistent,
    this.timezoneInRestrictedRegion = false,
    this.osPlatformSummary = '',
    this.cookieEnabled = true,
    this.gpuRenderer = '未知',
    this.canvasFingerprint = '--',
    this.webglFingerprint = '--',
  });

  final bool collected;
  final bool cnBrowserOrWebView;
  final bool cnDeviceBrand;
  final String? deviceBrandLabel;
  final FontRegionInference fontInference;
  final bool simplifiedChineseLocale;
  final List<String> locales;
  final bool? languageConsistent;
  final bool emojiFlagRendered;
  final String timezoneName;
  final int timezoneOffsetMinutes;
  final bool? timezoneConsistent;
  final bool timezoneInRestrictedRegion;
  final String osPlatformSummary;
  final bool cookieEnabled;
  final String gpuRenderer;
  final String canvasFingerprint;
  final String webglFingerprint;

  String get timezoneDisplay {
    final hours = timezoneOffsetMinutes ~/ 60;
    final mins = timezoneOffsetMinutes.abs() % 60;
    final sign = timezoneOffsetMinutes >= 0 ? '+' : '-';
    final utc = mins == 0
        ? 'UTC$sign${hours.abs()}'
        : 'UTC$sign${hours.abs()}:${mins.toString().padLeft(2, '0')}';
    return timezoneName.isEmpty ? utc : '$timezoneName ($utc)';
  }
}

@immutable
class ClaudeStatusComponent {
  const ClaudeStatusComponent({
    required this.id,
    required this.name,
    required this.status,
    this.uptime,
    this.days = const [],
  });

  final String id;
  final String name;
  final String status;
  final String? uptime;
  final List<String> days;

  String get statusLabel => switch (status) {
    'operational' => 'Operational',
    'degraded_performance' => 'Degraded',
    'partial_outage' => 'Partial Outage',
    'major_outage' => 'Major Outage',
    'under_maintenance' => 'Maintenance',
    _ => status,
  };
}

@immutable
class ClaudeStatusBoardResult {
  const ClaudeStatusBoardResult({
    this.isLoading = false,
    this.error,
    this.components = const [],
    this.updatedAt,
  });

  final bool isLoading;
  final String? error;
  final List<ClaudeStatusComponent> components;
  final DateTime? updatedAt;
}

@immutable
class ClaudeEnvState {
  const ClaudeEnvState({
    this.isScanning = false,
    this.hasScanned = false,
    this.hideIp = false,
    this.includeLocalEnvironment = true,
    this.scanEpoch = 0,
    this.lastPopupScanEpoch = -1,
    this.siteExit = const ExitEndpointSlot(),
    this.cloudflareExit = const ExitEndpointSlot(),
    this.claudeExit = const ExitEndpointSlot(),
    this.availability = const ClaudeAvailabilityResult(),
    this.dnsLeak = const DnsLeakResult(),
    this.webRtcLeak = const WebRtcLeakResult(),
    this.localEnv = const LocalEnvironmentInfo(),
    this.statusBoard = const ClaudeStatusBoardResult(),
    this.assessment = const ClaudeRiskAssessment.initial(),
    this.errorMessage,
  });

  final bool isScanning;
  final bool hasScanned;
  final bool hideIp;
  final bool includeLocalEnvironment;
  final int scanEpoch;
  final int lastPopupScanEpoch;
  final ExitEndpointSlot siteExit;
  final ExitEndpointSlot cloudflareExit;
  final ExitEndpointSlot claudeExit;
  final ClaudeAvailabilityResult availability;
  final DnsLeakResult dnsLeak;
  final WebRtcLeakResult webRtcLeak;
  final LocalEnvironmentInfo localEnv;
  final ClaudeStatusBoardResult statusBoard;
  final ClaudeRiskAssessment assessment;
  final String? errorMessage;

  ExitIpInfo? get primaryExitInfo =>
      claudeExit.info ?? siteExit.info ?? cloudflareExit.info;

  ClaudeEnvState copyWith({
    bool? isScanning,
    bool? hasScanned,
    bool? hideIp,
    bool? includeLocalEnvironment,
    int? scanEpoch,
    int? lastPopupScanEpoch,
    ExitEndpointSlot? siteExit,
    ExitEndpointSlot? cloudflareExit,
    ExitEndpointSlot? claudeExit,
    ClaudeAvailabilityResult? availability,
    DnsLeakResult? dnsLeak,
    WebRtcLeakResult? webRtcLeak,
    LocalEnvironmentInfo? localEnv,
    ClaudeStatusBoardResult? statusBoard,
    ClaudeRiskAssessment? assessment,
    String? errorMessage,
    bool clearError = false,
  }) {
    return ClaudeEnvState(
      isScanning: isScanning ?? this.isScanning,
      hasScanned: hasScanned ?? this.hasScanned,
      hideIp: hideIp ?? this.hideIp,
      includeLocalEnvironment:
          includeLocalEnvironment ?? this.includeLocalEnvironment,
      scanEpoch: scanEpoch ?? this.scanEpoch,
      lastPopupScanEpoch: lastPopupScanEpoch ?? this.lastPopupScanEpoch,
      siteExit: siteExit ?? this.siteExit,
      cloudflareExit: cloudflareExit ?? this.cloudflareExit,
      claudeExit: claudeExit ?? this.claudeExit,
      availability: availability ?? this.availability,
      dnsLeak: dnsLeak ?? this.dnsLeak,
      webRtcLeak: webRtcLeak ?? this.webRtcLeak,
      localEnv: localEnv ?? this.localEnv,
      statusBoard: statusBoard ?? this.statusBoard,
      assessment: assessment ?? this.assessment,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}
