import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:fl_clash/common/ip_quality.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';

import 'claude_env_models.dart';
import 'claude_region_policy.dart';
import 'claude_stun_probe.dart';

String maskClaudeIp(String? ip) {
  if (ip == null || ip.isEmpty) {
    return '--';
  }
  if (ip.contains('.')) {
    final parts = ip.split('.');
    if (parts.length == 4) {
      return '${parts[0]}.*.*.${parts[3]}';
    }
  }
  if (ip.contains(':')) {
    final parts = ip.split(':');
    if (parts.length >= 2) {
      return '${parts.first}:*:*:${parts.last}';
    }
  }
  return '*****';
}

Map<String, String> parseCdnCgiTrace(String body) {
  final result = <String, String>{};
  for (final rawLine in LineSplitter.split(body)) {
    final idx = rawLine.indexOf('=');
    if (idx <= 0) {
      continue;
    }
    final key = rawLine.substring(0, idx).trim();
    final value = rawLine.substring(idx + 1).trim();
    if (key.isNotEmpty) {
      result[key] = value;
    }
  }
  return result;
}

Future<String?> fetchTraceExitIp(
  Dio dio,
  String url, {
  CancelToken? cancelToken,
  Duration timeout = const Duration(seconds: 8),
}) async {
  try {
    final response = await dio
        .get<String>(
          url,
          cancelToken: cancelToken,
          options: Options(
            responseType: ResponseType.plain,
            validateStatus: (_) => true,
            headers: const {'Cache-Control': 'no-store'},
          ),
        )
        .timeout(timeout);
    if (response.statusCode != HttpStatus.ok || response.data == null) {
      return null;
    }
    final trace = parseCdnCgiTrace(response.data!);
    final ip = trace['ip'];
    return isPublicIpAddress(ip) ? ip : null;
  } catch (_) {
    return null;
  }
}

Future<String?> fetchGeneralExitIpv4(
  Dio dio, {
  CancelToken? cancelToken,
  Duration timeout = const Duration(seconds: 8),
}) async {
  const endpoints = [
    'https://api.ipify.org?format=json',
    'https://ident.me/json',
    'https://ipv4.icanhazip.com',
  ];
  for (final url in endpoints) {
    try {
      final response = await dio
          .get<String>(
            url,
            cancelToken: cancelToken,
            options: Options(
              responseType: ResponseType.plain,
              validateStatus: (_) => true,
              headers: const {'Cache-Control': 'no-store'},
            ),
          )
          .timeout(timeout);
      if (response.statusCode != HttpStatus.ok || response.data == null) {
        continue;
      }
      final body = response.data!.trim();
      if (body.startsWith('{')) {
        final decoded = jsonDecode(body);
        if (decoded is Map && decoded['ip'] is String) {
          final ip = (decoded['ip'] as String).trim();
          if (isPublicIpAddress(ip)) {
            return ip;
          }
        }
      } else if (isPublicIpAddress(body)) {
        return body;
      }
    } catch (_) {
      continue;
    }
  }
  return null;
}

Future<ExitIpInfo?> lookupDetailedIpInfo(
  Dio dio,
  String ip, {
  CancelToken? cancelToken,
  Duration timeout = const Duration(seconds: 8),
}) async {
  ExitIpInfo? primary = await _queryIpQueryIo(
    dio,
    ip,
    cancelToken: cancelToken,
    timeout: timeout,
  );
  if (primary != null) {
    return primary;
  }

  primary = await _queryIpApiIs(
    dio,
    ip,
    cancelToken: cancelToken,
    timeout: timeout,
  );
  if (primary != null) {
    return primary;
  }

  primary = await _queryIpWhoIs(
    dio,
    ip,
    cancelToken: cancelToken,
    timeout: timeout,
  );
  final fallbackQuality = await _lookupIpQualitySafe(
    dio,
    ip,
    cancelToken: cancelToken,
    timeout: timeout,
  );
  if (primary != null && fallbackQuality != null) {
    return primary.copyWith(
      asn:
          primary.asn ??
          (fallbackQuality.asn != null ? 'AS${fallbackQuality.asn}' : null),
      organization: primary.organization ?? fallbackQuality.organization,
      isDatacenter:
          primary.isDatacenter ?? (fallbackQuality.type == IpType.hosting),
      isVpn: primary.isVpn ?? fallbackQuality.isVpn,
      isProxy: primary.isProxy ?? fallbackQuality.isProxy,
      isTor: primary.isTor ?? fallbackQuality.isTor,
      isAbuser: primary.isAbuser ?? fallbackQuality.isAbuser,
    );
  }
  if (primary != null) {
    return primary;
  }

  final ipApiCom = await _queryIpApiCom(
    dio,
    ip,
    cancelToken: cancelToken,
    timeout: timeout,
  );
  if (ipApiCom != null) {
    return ipApiCom;
  }

  if (fallbackQuality != null) {
    return ExitIpInfo(
      ip: ip,
      asn: fallbackQuality.asn != null ? 'AS${fallbackQuality.asn}' : null,
      organization: fallbackQuality.organization,
      isDatacenter: fallbackQuality.type == IpType.hosting,
      isVpn: fallbackQuality.isVpn,
      isProxy: fallbackQuality.isProxy,
      isTor: fallbackQuality.isTor,
      isAbuser: fallbackQuality.isAbuser,
      source: fallbackQuality.source.label,
    );
  }
  return ExitIpInfo(ip: ip);
}

String? _formatAsn(Object? rawAsn) {
  if (rawAsn == null) {
    return null;
  }
  final text = rawAsn.toString().trim();
  if (text.isEmpty) {
    return null;
  }
  return text.toUpperCase().startsWith('AS') ? text.toUpperCase() : 'AS$text';
}

Future<ExitIpInfo?> _queryIpQueryIo(
  Dio dio,
  String ip, {
  CancelToken? cancelToken,
  required Duration timeout,
}) async {
  try {
    final response = await dio
        .get<String>(
          'https://api.ipquery.io/${Uri.encodeComponent(ip)}?format=json',
          cancelToken: cancelToken,
          options: Options(
            responseType: ResponseType.plain,
            validateStatus: (_) => true,
          ),
        )
        .timeout(timeout);
    if (response.statusCode != HttpStatus.ok || response.data == null) {
      return null;
    }
    final json = jsonDecode(response.data!);
    if (json is! Map<String, dynamic>) {
      return null;
    }
    final location = json['location'];
    if (location is! Map) {
      return null;
    }
    final countryCode = (location['country_code'] as String?)?.trim();
    if (countryCode == null || countryCode.length != 2) {
      return null;
    }
    final ispObj = json['isp'];
    final riskObj = json['risk'];
    final org = ispObj is Map
        ? (ispObj['org'] as String?) ?? (ispObj['isp'] as String?)
        : null;
    final isp = ispObj is Map ? ispObj['isp'] as String? ?? org : org;
    return ExitIpInfo(
      ip: ip,
      countryCode: countryCode.toUpperCase(),
      countryName: countryDisplayName(
        countryCode,
        fallback: location['country'] as String?,
      ),
      region: location['state'] as String?,
      city: location['city'] as String?,
      timezone: location['timezone'] as String?,
      asn: ispObj is Map ? _formatAsn(ispObj['asn']) : null,
      organization: org,
      isp: isp,
      isDatacenter: riskObj is Map ? riskObj['is_datacenter'] as bool? : null,
      isVpn: riskObj is Map ? riskObj['is_vpn'] as bool? : null,
      isProxy: riskObj is Map ? riskObj['is_proxy'] as bool? : null,
      isTor: riskObj is Map ? riskObj['is_tor'] as bool? : null,
      source: 'ipquery.io',
    );
  } catch (_) {
    return null;
  }
}

Future<IpQuality?> _lookupIpQualitySafe(
  Dio dio,
  String ip, {
  CancelToken? cancelToken,
  required Duration timeout,
}) async {
  final token = cancelToken ?? CancelToken();
  try {
    return await lookupIpQuality(dio, ip, cancelToken: token, timeout: timeout);
  } catch (_) {
    return null;
  }
}

Future<ExitIpInfo?> _queryIpApiIs(
  Dio dio,
  String ip, {
  CancelToken? cancelToken,
  required Duration timeout,
}) async {
  try {
    final response = await dio
        .get<String>(
          'https://api.ipapi.is/?q=${Uri.encodeQueryComponent(ip)}',
          cancelToken: cancelToken,
          options: Options(
            responseType: ResponseType.plain,
            validateStatus: (_) => true,
          ),
        )
        .timeout(timeout);
    if (response.statusCode != HttpStatus.ok || response.data == null) {
      return null;
    }
    final json = jsonDecode(response.data!);
    if (json is! Map<String, dynamic>) {
      return null;
    }
    final location = json['location'];
    final asnObj = json['asn'];
    final companyObj = json['company'];
    final countryCode = location is Map
        ? (location['country_code'] as String?)?.trim()
        : null;
    if (countryCode == null || countryCode.length != 2) {
      return null;
    }
    final countryRaw = location is Map ? location['country'] as String? : null;
    final region = location is Map ? location['state'] as String? : null;
    final city = location is Map ? location['city'] as String? : null;
    final timezone = location is Map ? location['timezone'] as String? : null;
    final asnNum = asnObj is Map ? asnObj['asn'] : null;
    final asnStr = _formatAsn(asnNum);
    final org =
        (asnObj is Map ? asnObj['org'] as String? : null) ??
        (companyObj is Map ? companyObj['name'] as String? : null);
    final isp =
        (companyObj is Map ? companyObj['name'] as String? : null) ?? org;

    return ExitIpInfo(
      ip: ip,
      countryCode: countryCode.toUpperCase(),
      countryName: countryDisplayName(countryCode, fallback: countryRaw),
      region: region,
      city: city,
      timezone: timezone,
      asn: asnStr,
      organization: org,
      isp: isp,
      isDatacenter: json['is_datacenter'] as bool?,
      isVpn: json['is_vpn'] as bool?,
      isProxy: json['is_proxy'] as bool?,
      isTor: json['is_tor'] as bool?,
      isCrawler: json['is_crawler'] as bool?,
      isAbuser: json['is_abuser'] as bool?,
      source: 'ipapi.is',
    );
  } catch (_) {
    return null;
  }
}

Future<ExitIpInfo?> _queryIpWhoIs(
  Dio dio,
  String ip, {
  CancelToken? cancelToken,
  required Duration timeout,
}) async {
  try {
    final response = await dio
        .get<String>(
          'https://ipwho.is/${Uri.encodeComponent(ip)}',
          cancelToken: cancelToken,
          options: Options(
            responseType: ResponseType.plain,
            validateStatus: (_) => true,
          ),
        )
        .timeout(timeout);
    if (response.statusCode != HttpStatus.ok || response.data == null) {
      return null;
    }
    final json = jsonDecode(response.data!);
    if (json is! Map<String, dynamic> || json['success'] != true) {
      return null;
    }
    final conn = json['connection'];
    final tz = json['timezone'];
    final countryCode = json['country_code'] as String?;
    final asnNum = conn is Map ? conn['asn'] : null;
    final offsetSec = tz is Map ? tz['offset'] as int? : null;
    return ExitIpInfo(
      ip: ip,
      countryCode: countryCode,
      countryName: countryDisplayName(
        countryCode,
        fallback: json['country'] as String?,
      ),
      region: json['region'] as String?,
      city: json['city'] as String?,
      timezone: tz is Map ? tz['id'] as String? : null,
      timezoneOffsetMinutes: offsetSec != null ? offsetSec ~/ 60 : null,
      asn: asnNum != null ? 'AS$asnNum' : null,
      organization: conn is Map ? conn['org'] as String? : null,
      isp: conn is Map ? conn['isp'] as String? : null,
      source: 'ipwho.is',
    );
  } catch (_) {
    return null;
  }
}

Future<ExitIpInfo?> _queryIpApiCom(
  Dio dio,
  String ip, {
  CancelToken? cancelToken,
  required Duration timeout,
}) async {
  try {
    final response = await dio
        .get<String>(
          'http://ip-api.com/json/${Uri.encodeComponent(ip)}'
          '?fields=status,country,countryCode,regionName,city,timezone,offset,'
          'isp,org,as,proxy,hosting',
          cancelToken: cancelToken,
          options: Options(
            responseType: ResponseType.plain,
            validateStatus: (_) => true,
          ),
        )
        .timeout(timeout);
    if (response.statusCode != HttpStatus.ok || response.data == null) {
      return null;
    }
    final json = jsonDecode(response.data!);
    if (json is! Map<String, dynamic> || json['status'] != 'success') {
      return null;
    }
    final countryCode = json['countryCode'] as String?;
    final asRaw = json['as'] as String?;
    final asnToken = asRaw != null && asRaw.isNotEmpty
        ? asRaw.split(' ').first
        : null;
    final offsetSec = json['offset'] as int?;
    return ExitIpInfo(
      ip: ip,
      countryCode: countryCode,
      countryName: countryDisplayName(
        countryCode,
        fallback: json['country'] as String?,
      ),
      region: json['regionName'] as String?,
      city: json['city'] as String?,
      timezone: json['timezone'] as String?,
      timezoneOffsetMinutes: offsetSec != null ? offsetSec ~/ 60 : null,
      asn: asnToken,
      organization: (json['org'] as String?) ?? (json['isp'] as String?),
      isp: json['isp'] as String?,
      isDatacenter: json['hosting'] as bool?,
      isProxy: json['proxy'] as bool?,
      source: 'ip-api.com',
    );
  } catch (_) {
    return null;
  }
}

Future<int?> measureEndpointRtt(
  Dio dio,
  String url, {
  CancelToken? cancelToken,
  Duration timeout = const Duration(seconds: 6),
}) async {
  final sw = Stopwatch()..start();
  try {
    final response = await dio
        .get<String>(
          url,
          cancelToken: cancelToken,
          options: Options(
            responseType: ResponseType.plain,
            validateStatus: (_) => true,
            headers: const {'Cache-Control': 'no-store'},
          ),
        )
        .timeout(timeout);
    sw.stop();
    if (response.statusCode == HttpStatus.ok ||
        response.statusCode == HttpStatus.noContent) {
      return sw.elapsedMilliseconds.clamp(1, 99999);
    }
    return null;
  } catch (_) {
    return null;
  }
}

Future<ClaudeAvailabilityResult> probeClaudeAvailability(
  Dio dio, {
  CancelToken? cancelToken,
}) async {
  final results = await Future.wait<Object?>([
    measureEndpointRtt(
      dio,
      'https://claude.ai/cdn-cgi/trace',
      cancelToken: cancelToken,
    ),
    measureEndpointRtt(
      dio,
      'https://anthropic.com/cdn-cgi/trace',
      cancelToken: cancelToken,
    ),
    _fetchSummaryStatus(dio, cancelToken: cancelToken),
  ]);
  final claudeRtt = results[0] as int?;
  final anthropicRtt = results[1] as int?;
  final summary = results[2] as ({String indicator, String description})?;
  return ClaudeAvailabilityResult(
    isLoading: false,
    claudeRttMs: claudeRtt,
    claudeReachable: claudeRtt != null,
    anthropicRttMs: anthropicRtt,
    anthropicReachable: anthropicRtt != null,
    serviceStatusIndicator: summary?.indicator,
    serviceStatusDescription: summary?.description,
  );
}

Future<({String indicator, String description})?> _fetchSummaryStatus(
  Dio dio, {
  CancelToken? cancelToken,
}) async {
  try {
    final response = await dio
        .get<String>(
          'https://status.claude.com/api/v2/summary.json',
          cancelToken: cancelToken,
          options: Options(
            responseType: ResponseType.plain,
            validateStatus: (_) => true,
            headers: const {'Cache-Control': 'no-store'},
          ),
        )
        .timeout(const Duration(seconds: 8));
    if (response.statusCode != HttpStatus.ok || response.data == null) {
      return null;
    }
    final json = jsonDecode(response.data!);
    if (json is! Map<String, dynamic>) {
      return null;
    }
    final status = json['status'];
    if (status is! Map) {
      return null;
    }
    return (
      indicator: (status['indicator'] as String?) ?? 'unknown',
      description: (status['description'] as String?) ?? '',
    );
  } catch (_) {
    return null;
  }
}

Future<DnsLeakResult> probeDnsLeak(
  Dio dio, {
  String? expectedCountryCode,
  bool deepScan = false,
  CancelToken? cancelToken,
}) async {
  final servers = <DnsServerEntry>[];
  final seenIps = <String>{};

  try {
    final token = _randomToken(10);
    final batchCount = deepScan ? 8 : 3;
    await Future.wait([
      for (var i = 1; i <= batchCount; i++)
        InternetAddress.lookup('$i.$token.bash.ws')
            .timeout(const Duration(seconds: 3))
            .catchError((_) => <InternetAddress>[]),
    ]);
    final response = await dio
        .get<String>(
          'https://bash.ws/dnsleak/test/$token?json',
          cancelToken: cancelToken,
          options: Options(
            responseType: ResponseType.plain,
            validateStatus: (_) => true,
            headers: const {'Cache-Control': 'no-store'},
          ),
        )
        .timeout(const Duration(seconds: 8));
    if (response.statusCode == HttpStatus.ok && response.data != null) {
      final list = jsonDecode(response.data!);
      if (list is List) {
        for (final item in list) {
          if (item is! Map || item['type'] != 'dns') {
            continue;
          }
          final ip = (item['ip'] as String?)?.trim();
          if (ip == null || !isPublicIpAddress(ip) || !seenIps.add(ip)) {
            continue;
          }
          final cc = (item['country'] as String?)?.trim().toUpperCase();
          servers.add(
            DnsServerEntry(
              ip: ip,
              countryCode: cc,
              countryName: countryDisplayName(
                cc,
                fallback: item['country_name'] as String?,
              ),
              isp: item['asn'] as String?,
            ),
          );
        }
      }
    }
  } catch (_) {}

  if (servers.isEmpty) {
    try {
      final response = await dio
          .get<String>(
            'http://edns.ip-api.com/json',
            cancelToken: cancelToken,
            options: Options(
              responseType: ResponseType.plain,
              validateStatus: (_) => true,
            ),
          )
          .timeout(const Duration(seconds: 6));
      if (response.statusCode == HttpStatus.ok && response.data != null) {
        final json = jsonDecode(response.data!);
        final dns = json is Map ? json['dns'] : null;
        if (dns is Map && dns['ip'] is String) {
          final ip = (dns['ip'] as String).trim();
          if (isPublicIpAddress(ip)) {
            final geo =
                await _queryIpWhoIs(
                  dio,
                  ip,
                  cancelToken: cancelToken,
                  timeout: const Duration(seconds: 5),
                ) ??
                await _queryIpQueryIo(
                  dio,
                  ip,
                  cancelToken: cancelToken,
                  timeout: const Duration(seconds: 5),
                );
            servers.add(
              DnsServerEntry(
                ip: ip,
                countryCode: geo?.countryCode,
                countryName: geo?.countryName,
                isp: (dns['geo'] as String?) ?? geo?.isp,
              ),
            );
          }
        }
      }
    } catch (_) {}
  }

  if (servers.isEmpty) {
    return DnsLeakResult(state: ProbeLoadState.unavailable, deepScan: deepScan);
  }

  final expected = expectedCountryCode?.trim().toUpperCase();
  var leaked = false;
  var leakedToRestricted = false;
  for (final s in servers) {
    final cc = s.countryCode?.trim().toUpperCase();
    if (cc != null && claudeUnsupportedCountries.contains(cc)) {
      leaked = true;
      leakedToRestricted = true;
    } else if (expected != null &&
        expected.isNotEmpty &&
        cc != null &&
        cc.isNotEmpty &&
        cc != expected) {
      leaked = true;
    }
  }

  return DnsLeakResult(
    state: ProbeLoadState.ready,
    leaked: leaked,
    leakedToRestricted: leakedToRestricted,
    servers: List.unmodifiable(servers),
    deepScan: deepScan,
  );
}

String _randomToken(int length) {
  const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
  final rng = Random.secure();
  return String.fromCharCodes([
    for (var i = 0; i < length; i++)
      chars.codeUnitAt(rng.nextInt(chars.length)),
  ]);
}

List<ClaudeStatusComponent> parseClaudeStatusSummary(String jsonBody) {
  final decoded = jsonDecode(jsonBody);
  if (decoded is! Map<String, dynamic>) {
    return const [];
  }
  final rawList = decoded['components'];
  if (rawList is! List) {
    return const [];
  }
  const preferredOrder = [
    'claude.ai',
    'Claude Platform on AWS',
    'Claude Console (platform.claude.com)',
    'Claude in Microsoft Foundry',
    'Claude API (api.anthropic.com)',
    'Claude Models on Google Cloud (Anthropic managed)',
    'Claude Code',
  ];
  final byName = <String, ClaudeStatusComponent>{};
  for (final item in rawList) {
    if (item is! Map) {
      continue;
    }
    final name = (item['name'] as String?) ?? '';
    if (name.isEmpty) {
      continue;
    }
    final status = (item['status'] as String?) ?? 'unknown';
    final id = (item['id'] as String?) ?? name;
    final daysRaw = item['days'];
    final days = daysRaw is List
        ? [for (final d in daysRaw) d.toString()]
        : const <String>[];
    final uptime = item['uptime']?.toString();
    byName[name] = ClaudeStatusComponent(
      id: id,
      name: name,
      status: status,
      uptime: uptime,
      days: days,
    );
  }
  final ordered = <ClaudeStatusComponent>[];
  for (final name in preferredOrder) {
    final match = byName.remove(name);
    if (match != null) {
      ordered.add(match);
    }
  }
  ordered.addAll(byName.values);
  return ordered;
}

Future<ClaudeStatusBoardResult> fetchClaudeStatusBoard(
  Dio dio, {
  CancelToken? cancelToken,
}) async {
  try {
    final results = await Future.wait([
      dio
          .get<String>(
            'https://status.claude.com/api/v2/summary.json',
            cancelToken: cancelToken,
            options: Options(
              responseType: ResponseType.plain,
              validateStatus: (_) => true,
              headers: const {'Cache-Control': 'no-store'},
            ),
          )
          .timeout(const Duration(seconds: 8))
          .catchError(
            (_) => Response<String>(requestOptions: RequestOptions()),
          ),
      dio
          .get<String>(
            'https://ipkk.com/api/claude-status',
            cancelToken: cancelToken,
            options: Options(
              responseType: ResponseType.plain,
              validateStatus: (_) => true,
              headers: const {'Cache-Control': 'no-store'},
            ),
          )
          .timeout(const Duration(seconds: 6))
          .catchError(
            (_) => Response<String>(requestOptions: RequestOptions()),
          ),
    ]);

    final officialRes = results[0];
    final historyRes = results[1];

    final officialList =
        officialRes.statusCode == HttpStatus.ok && officialRes.data != null
        ? parseClaudeStatusSummary(officialRes.data!)
        : const <ClaudeStatusComponent>[];
    final historyList =
        historyRes.statusCode == HttpStatus.ok && historyRes.data != null
        ? parseClaudeStatusSummary(historyRes.data!)
        : const <ClaudeStatusComponent>[];

    if (officialList.isEmpty && historyList.isEmpty) {
      return const ClaudeStatusBoardResult(
        isLoading: false,
        error: '暂时无法获取 Claude 运行状态',
      );
    }

    final historyByName = {for (final c in historyList) c.name: c};
    final merged = officialList.isNotEmpty
        ? [
            for (final c in officialList)
              ClaudeStatusComponent(
                id: c.id,
                name: c.name,
                status: c.status,
                uptime: historyByName[c.name]?.uptime ?? c.uptime,
                days: historyByName[c.name]?.days ?? c.days,
              ),
          ]
        : historyList;

    return ClaudeStatusBoardResult(
      isLoading: false,
      components: List.unmodifiable(merged),
      updatedAt: DateTime.now(),
    );
  } catch (_) {
    return const ClaudeStatusBoardResult(
      isLoading: false,
      error: '暂时无法获取 Claude 运行状态',
    );
  }
}
