import 'claude_env_models.dart';
import 'claude_region_policy.dart';

abstract final class ClaudeRiskWeights {
  static const int usableThreshold = 10;
  static const int unsupportedRegionScore = 100;

  static const int tor = 45;
  static const int vpn = 25;
  static const int proxy = 25;
  static const int datacenter = 25;
  static const int abuser = 20;
  static const int crawler = 12;

  static const int webrtcLeak = 25;
  static const int webrtcLeakRestricted = 35;
  static const int dnsLeak = 20;
  static const int dnsLeakRestricted = 30;

  static const int timezoneMismatch = 6;
  static const int timezoneRestricted = 7;
  static const int fontRegionRestricted = 6;
  static const int simplifiedChineseLocale = 3;
  static const int languageMismatch = 4;
  static const int cnDeviceBrand = 4;
  static const int cnBrowserOrWebView = 4;
}

ClaudeRiskAssessment evaluateClaudeRisk({
  required ExitIpInfo? primaryExit,
  required DnsLeakResult dnsLeak,
  required WebRtcLeakResult webRtcLeak,
  required LocalEnvironmentInfo localEnv,
  required bool includeLocalEnvironment,
}) {
  if (primaryExit == null) {
    return ClaudeRiskAssessment(
      score: 0,
      grade: ClaudeRiskGrade.aPlus,
      regionRestricted: false,
      determined: false,
      includeLocalEnvironment: includeLocalEnvironment,
      factors: const [
        ClaudeRiskFactor(
          message: '暂未获取到出口 IP 信息，请点击“重新检测”。',
          kind: ClaudeRiskFactorKind.notice,
        ),
      ],
      summary: '暂未获取到有效出口 IP，无法完成评估',
    );
  }

  final factors = <ClaudeRiskFactor>[];
  var score = 0;

  final regionSupported = isClaudeRegionSupported(primaryExit.countryCode);
  final regionRestricted = regionSupported == false;

  if (regionRestricted) {
    final regionName = countryDisplayName(
      primaryExit.countryCode,
      fallback: primaryExit.countryName,
    );
    factors.add(
      ClaudeRiskFactor(
        message: '出口 IP 所在地区（$regionName）不在 Claude 支持范围内',
        kind: ClaudeRiskFactorKind.restricted,
        points: ClaudeRiskWeights.unsupportedRegionScore,
      ),
    );
    score = ClaudeRiskWeights.unsupportedRegionScore;
  }

  if (primaryExit.isTor == true) {
    score += ClaudeRiskWeights.tor;
    factors.add(
      const ClaudeRiskFactor(
        message: '出口 IP 被识别为 Tor 节点',
        kind: ClaudeRiskFactorKind.network,
        points: ClaudeRiskWeights.tor,
      ),
    );
  }
  if (primaryExit.isVpn == true) {
    score += ClaudeRiskWeights.vpn;
    factors.add(
      const ClaudeRiskFactor(
        message: '出口 IP 带有 VPN 匿名出口标记',
        kind: ClaudeRiskFactorKind.network,
        points: ClaudeRiskWeights.vpn,
      ),
    );
  }
  if (primaryExit.isProxy == true) {
    score += ClaudeRiskWeights.proxy;
    factors.add(
      const ClaudeRiskFactor(
        message: '出口 IP 被识别为公开代理（Proxy）',
        kind: ClaudeRiskFactorKind.network,
        points: ClaudeRiskWeights.proxy,
      ),
    );
  }
  if (primaryExit.isDatacenter == true) {
    score += ClaudeRiskWeights.datacenter;
    factors.add(
      const ClaudeRiskFactor(
        message: '出口 IP 属于机房（IDC / Hosting）地址',
        kind: ClaudeRiskFactorKind.network,
        points: ClaudeRiskWeights.datacenter,
      ),
    );
  }
  if (primaryExit.isAbuser == true) {
    score += ClaudeRiskWeights.abuser;
    factors.add(
      const ClaudeRiskFactor(
        message: '出口 IP 存在历史滥用记录',
        kind: ClaudeRiskFactorKind.abuse,
        points: ClaudeRiskWeights.abuser,
      ),
    );
  }
  if (primaryExit.isCrawler == true) {
    score += ClaudeRiskWeights.crawler;
    factors.add(
      const ClaudeRiskFactor(
        message: '出口 IP 存在自动化爬虫（Crawler）特征',
        kind: ClaudeRiskFactorKind.abuse,
        points: ClaudeRiskWeights.crawler,
      ),
    );
  }

  if (includeLocalEnvironment) {
    if (webRtcLeak.state == ProbeLoadState.ready && webRtcLeak.leaked) {
      final pts = webRtcLeak.leakedToRestricted
          ? ClaudeRiskWeights.webrtcLeakRestricted
          : ClaudeRiskWeights.webrtcLeak;
      score += pts;
      factors.add(
        ClaudeRiskFactor(
          message: webRtcLeak.leakedToRestricted
              ? 'WebRTC UDP 泄露了受限地区公网 IP'
              : 'WebRTC UDP 出口与代理出口不一致',
          kind: ClaudeRiskFactorKind.strong,
          points: pts,
        ),
      );
    } else if (webRtcLeak.state == ProbeLoadState.unavailable ||
        (webRtcLeak.state == ProbeLoadState.ready && webRtcLeak.ips.isEmpty)) {
      factors.add(
        const ClaudeRiskFactor(
          message: '未取得 WebRTC 公网地址，本次未纳入评估。',
          kind: ClaudeRiskFactorKind.notice,
        ),
      );
    }

    if (dnsLeak.state == ProbeLoadState.ready && dnsLeak.leaked) {
      final pts = dnsLeak.leakedToRestricted
          ? ClaudeRiskWeights.dnsLeakRestricted
          : ClaudeRiskWeights.dnsLeak;
      score += pts;
      factors.add(
        ClaudeRiskFactor(
          message: dnsLeak.leakedToRestricted
              ? 'DNS 解析出口泄露至受限地区'
              : 'DNS 解析出口与代理所在国家不一致',
          kind: ClaudeRiskFactorKind.strong,
          points: pts,
        ),
      );
    }

    if (localEnv.collected) {
      if (localEnv.timezoneConsistent == false) {
        score += ClaudeRiskWeights.timezoneMismatch;
        factors.add(
          const ClaudeRiskFactor(
            message: '本地时区与查询 IP 所在国家的可用时区不一致',
            kind: ClaudeRiskFactorKind.weak,
            points: ClaudeRiskWeights.timezoneMismatch,
          ),
        );
      }
      if (localEnv.timezoneInRestrictedRegion) {
        score += ClaudeRiskWeights.timezoneRestricted;
        factors.add(
          const ClaudeRiskFactor(
            message: '本地时区所属地区位于该应用受限地区',
            kind: ClaudeRiskFactorKind.weak,
            points: ClaudeRiskWeights.timezoneRestricted,
          ),
        );
      }
      if (localEnv.fontInference.restrictedHint) {
        score += ClaudeRiskWeights.fontRegionRestricted;
        factors.add(
          const ClaudeRiskFactor(
            message: '字体线索关联该应用受限地区',
            kind: ClaudeRiskFactorKind.weak,
            points: ClaudeRiskWeights.fontRegionRestricted,
          ),
        );
      }
      if (localEnv.simplifiedChineseLocale) {
        score += ClaudeRiskWeights.simplifiedChineseLocale;
        factors.add(
          const ClaudeRiskFactor(
            message: '系统语言包含简体中文环境',
            kind: ClaudeRiskFactorKind.weak,
            points: ClaudeRiskWeights.simplifiedChineseLocale,
          ),
        );
      }
      if (localEnv.languageConsistent == false) {
        score += ClaudeRiskWeights.languageMismatch;
        factors.add(
          const ClaudeRiskFactor(
            message: '系统首选语言与出口 IP 所在地区不一致',
            kind: ClaudeRiskFactorKind.weak,
            points: ClaudeRiskWeights.languageMismatch,
          ),
        );
      }
      if (localEnv.cnDeviceBrand) {
        score += ClaudeRiskWeights.cnDeviceBrand;
        factors.add(
          const ClaudeRiskFactor(
            message: '检测到中国产设备品牌特征',
            kind: ClaudeRiskFactorKind.weak,
            points: ClaudeRiskWeights.cnDeviceBrand,
          ),
        );
      }
      if (localEnv.cnBrowserOrWebView) {
        score += ClaudeRiskWeights.cnBrowserOrWebView;
        factors.add(
          const ClaudeRiskFactor(
            message: '检测到国内应用或浏览器环境特征',
            kind: ClaudeRiskFactorKind.weak,
            points: ClaudeRiskWeights.cnBrowserOrWebView,
          ),
        );
      }
    }
  } else {
    factors.add(
      const ClaudeRiskFactor(
        message: '已取消计入本地环境因素，仅评估网络与出口 IP 风险。',
        kind: ClaudeRiskFactorKind.notice,
      ),
    );
  }

  final clampedScore = regionRestricted ? 100 : score.clamp(0, 100);
  final grade = ClaudeRiskGrade.fromScore(clampedScore);

  final hasRiskyFactor = factors.any(
    (f) =>
        f.kind != ClaudeRiskFactorKind.notice &&
        f.kind != ClaudeRiskFactorKind.clear,
  );
  if (!hasRiskyFactor) {
    factors.insert(
      0,
      const ClaudeRiskFactor(
        message: '本次检测未发现明显风险因素。',
        kind: ClaudeRiskFactorKind.clear,
      ),
    );
  }

  final summary = regionRestricted
      ? '当前出口 IP 所在地区不支持 Claude，无法正常使用（风险分 $clampedScore，${grade.label}）'
      : clampedScore < ClaudeRiskWeights.usableThreshold
      ? '当前环境非常干净，可以放心使用 Claude（风险分 $clampedScore，${grade.label}）'
      : clampedScore <= 26
      ? '当前环境较为干净，可参考风险构成酌情使用（风险分 $clampedScore，${grade.label}）'
      : clampedScore <= 65
      ? '当前环境存在较高风控风险，建议更换节点或调整本地环境（风险分 $clampedScore，${grade.label}）'
      : '当前环境风险极高，不建议直接登录或注册 Claude（风险分 $clampedScore，${grade.label}）';

  return ClaudeRiskAssessment(
    score: clampedScore,
    grade: grade,
    regionRestricted: regionRestricted,
    determined: true,
    includeLocalEnvironment: includeLocalEnvironment,
    factors: List.unmodifiable(factors),
    summary: summary,
  );
}
