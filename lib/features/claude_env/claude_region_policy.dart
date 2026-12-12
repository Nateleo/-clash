import 'claude_env_models.dart';

const claudeUnsupportedCountries = <String>{
  'AF',
  'BY',
  'CD',
  'CF',
  'CN',
  'CU',
  'ER',
  'HK',
  'IR',
  'KP',
  'LY',
  'ML',
  'MM',
  'MO',
  'NI',
  'RU',
  'SD',
  'SO',
  'SS',
  'SY',
  'VE',
  'YE',
  'ZW',
};

const claudeRestrictedTimezones = <String>{
  'Asia/Shanghai',
  'Asia/Chongqing',
  'Asia/Harbin',
  'Asia/Urumqi',
  'Asia/Kashgar',
  'Asia/Hong_Kong',
  'Asia/Macau',
  'Europe/Moscow',
  'Europe/Kaliningrad',
  'Europe/Samara',
  'Asia/Yekaterinburg',
  'Asia/Novosibirsk',
  'Asia/Vladivostok',
  'Europe/Minsk',
  'Asia/Pyongyang',
  'Asia/Tehran',
  'Asia/Damascus',
  'America/Havana',
  'America/Caracas',
  'Asia/Kabul',
  'Asia/Yangon',
  'Africa/Khartoum',
};

const countryNamesZh = <String, String>{
  'US': '美国',
  'GB': '英国',
  'UK': '英国',
  'CA': '加拿大',
  'AU': '澳大利亚',
  'NZ': '新西兰',
  'IE': '爱尔兰',
  'SG': '新加坡',
  'JP': '日本',
  'KR': '韩国',
  'TW': '中国台湾',
  'HK': '中国香港',
  'MO': '中国澳门',
  'CN': '中国大陆',
  'DE': '德国',
  'FR': '法国',
  'NL': '荷兰',
  'CH': '瑞士',
  'SE': '瑞典',
  'NO': '挪威',
  'FI': '芬兰',
  'DK': '丹麦',
  'IT': '意大利',
  'ES': '西班牙',
  'PT': '葡萄牙',
  'BR': '巴西',
  'MX': '墨西哥',
  'AR': '阿根廷',
  'IN': '印度',
  'TH': '泰国',
  'VN': '越南',
  'ID': '印度尼西亚',
  'MY': '马来西亚',
  'PH': '菲律宾',
  'TR': '土耳其',
  'PL': '波兰',
  'IL': '以色列',
  'AE': '阿联酋',
  'RU': '俄罗斯',
  'BY': '白俄罗斯',
  'IR': '伊朗',
  'KP': '朝鲜',
};

const countryExpectedLanguages = <String, String>{
  'US': 'en',
  'GB': 'en',
  'AU': 'en',
  'CA': 'en',
  'NZ': 'en',
  'IE': 'en',
  'SG': 'en',
  'CN': 'zh',
  'TW': 'zh',
  'HK': 'zh',
  'MO': 'zh',
  'JP': 'ja',
  'KR': 'ko',
  'DE': 'de',
  'AT': 'de',
  'FR': 'fr',
  'ES': 'es',
  'MX': 'es',
  'AR': 'es',
  'IT': 'it',
  'RU': 'ru',
  'BR': 'pt',
  'PT': 'pt',
  'NL': 'nl',
  'SE': 'sv',
  'TH': 'th',
  'VN': 'vi',
  'ID': 'id',
  'TR': 'tr',
  'PL': 'pl',
};

const countryAllowedTimezoneOffsets = <String, Set<int>>{
  'US': {-600, -540, -480, -420, -360, -300, -240},
  'CA': {-480, -420, -360, -300, -240, -210, -180, -150},
  'GB': {0, 60},
  'IE': {0, 60},
  'DE': {60, 120},
  'FR': {60, 120},
  'NL': {60, 120},
  'CH': {60, 120},
  'IT': {60, 120},
  'ES': {60, 120},
  'PT': {0, 60},
  'SE': {60, 120},
  'PL': {60, 120},
  'JP': {540},
  'KR': {540},
  'SG': {480},
  'TW': {480},
  'HK': {480},
  'MO': {480},
  'CN': {480},
  'MY': {480},
  'PH': {480},
  'TH': {420},
  'VN': {420},
  'IN': {330},
  'AU': {480, 540, 570, 600, 630, 660},
  'NZ': {720, 780},
  'TR': {180},
  'IL': {120, 180},
  'AE': {240},
  'BR': {-300, -240, -180, -120},
};

class FontRegionRule {
  const FontRegionRule({
    required this.regionName,
    required this.countryCode,
    required this.fonts,
  });

  final String regionName;
  final String? countryCode;
  final List<String> fonts;
}

const fontRegionRules = <FontRegionRule>[
  FontRegionRule(
    regionName: '中国大陆',
    countryCode: 'CN',
    fonts: [
      'SimHei',
      'SimSun',
      'Microsoft YaHei',
      'FangSong',
      'KaiTi',
      'STSong',
      'STXihei',
      'PingFang SC',
      'Hiragino Sans GB',
      'Noto Sans CJK SC',
      'Source Han Sans SC',
      'WenQuanYi Micro Hei',
    ],
  ),
  FontRegionRule(
    regionName: '中国台湾',
    countryCode: 'TW',
    fonts: [
      'Microsoft JhengHei',
      'PMingLiU',
      'MingLiU',
      'PingFang TC',
      'BiauKai',
      'Apple LiGothic',
    ],
  ),
  FontRegionRule(
    regionName: '香港',
    countryCode: 'HK',
    fonts: ['PingFang HK', 'Microsoft JhengHei', 'MingLiU'],
  ),
  FontRegionRule(
    regionName: '日本',
    countryCode: 'JP',
    fonts: [
      'MS Gothic',
      'MS Mincho',
      'Yu Gothic',
      'Yu Mincho',
      'Meiryo',
      'Hiragino Kaku Gothic Pro',
      'Hiragino Mincho Pro',
      'Noto Sans CJK JP',
    ],
  ),
  FontRegionRule(
    regionName: '韩国',
    countryCode: 'KR',
    fonts: [
      'Malgun Gothic',
      'Batang',
      'Gulim',
      'Dotum',
      'Nanum Gothic',
      'Apple SD Gothic Neo',
      'Noto Sans CJK KR',
    ],
  ),
  FontRegionRule(regionName: '泰国', countryCode: 'TH', fonts: ['Leelawadee UI']),
  FontRegionRule(
    regionName: '越南',
    countryCode: 'VN',
    fonts: ['Noto Sans Vietnamese'],
  ),
  FontRegionRule(
    regionName: '印度',
    countryCode: 'IN',
    fonts: ['Mangal', 'Nirmala UI', 'Latha', 'Gautami', 'Kartika'],
  ),
  FontRegionRule(
    regionName: '俄罗斯',
    countryCode: 'RU',
    fonts: ['PT Sans', 'PT Serif', 'Yandex Sans'],
  ),
  FontRegionRule(
    regionName: '以色列',
    countryCode: 'IL',
    fonts: ['David', 'Miriam', 'Gisha', 'Levenim MT'],
  ),
];

bool? isClaudeRegionSupported(String? countryCode) {
  final code = countryCode?.trim().toUpperCase();
  if (code == null || code.length != 2) {
    return null;
  }
  return !claudeUnsupportedCountries.contains(code);
}

String countryDisplayName(String? countryCode, {String? fallback}) {
  final code = countryCode?.trim().toUpperCase();
  if (code != null && countryNamesZh.containsKey(code)) {
    return countryNamesZh[code]!;
  }
  if (fallback != null && fallback.trim().isNotEmpty) {
    return fallback.trim();
  }
  return code ?? '未知';
}

String countryFlagEmoji(String? countryCode) {
  final code = countryCode?.trim().toUpperCase();
  if (code == null || code.length != 2) {
    return '🌐';
  }
  final first = code.codeUnitAt(0);
  final second = code.codeUnitAt(1);
  if (first < 65 || first > 90 || second < 65 || second > 90) {
    return '🌐';
  }
  return String.fromCharCodes([0x1F1E6 + first - 65, 0x1F1E6 + second - 65]);
}

bool? isLanguageConsistentWithCountry(
  List<String> locales,
  String? countryCode,
) {
  final code = countryCode?.trim().toUpperCase();
  if (code == null || code.isEmpty || locales.isEmpty) {
    return null;
  }
  final expected = countryExpectedLanguages[code];
  if (expected == null) {
    return null;
  }
  final primary = locales.first.toLowerCase();
  return primary == expected ||
      primary.startsWith('$expected-') ||
      primary.startsWith('${expected}_');
}

bool? isTimezoneConsistentWithIp({
  required String localTimezoneName,
  required int localOffsetMinutes,
  String? ipTimezoneName,
  int? ipOffsetMinutes,
  String? ipCountryCode,
}) {
  if (ipTimezoneName != null &&
      ipTimezoneName.isNotEmpty &&
      localTimezoneName.isNotEmpty &&
      ipTimezoneName.toLowerCase() == localTimezoneName.toLowerCase()) {
    return true;
  }
  if (ipOffsetMinutes != null) {
    return localOffsetMinutes == ipOffsetMinutes;
  }
  final code = ipCountryCode?.trim().toUpperCase();
  if (code == null || code.isEmpty) {
    return null;
  }
  final allowed = countryAllowedTimezoneOffsets[code];
  if (allowed == null) {
    return null;
  }
  return allowed.contains(localOffsetMinutes);
}

bool isTimezoneInRestrictedRegion({
  required String timezoneName,
  required int offsetMinutes,
}) {
  if (claudeRestrictedTimezones.contains(timezoneName)) {
    return true;
  }
  final lower = timezoneName.toLowerCase();
  if (lower.contains('shanghai') ||
      lower.contains('chongqing') ||
      lower.contains('urumqi') ||
      lower.contains('hong_kong') ||
      lower.contains('macau') ||
      lower.contains('moscow') ||
      lower.contains('minsk') ||
      lower.contains('tehran') ||
      lower.contains('pyongyang')) {
    return true;
  }
  // Windows and some mobile runtimes report localized or abbreviation-only names.
  final normalized = timezoneName.trim().toUpperCase();
  if (offsetMinutes == 480 &&
      (normalized == 'CST' ||
          normalized.contains('CHINA') ||
          normalized.contains('中国'))) {
    return true;
  }
  return false;
}

FontRegionInference inferFontRegion(
  List<String> installedFonts,
  String? ipCountryCode,
) {
  if (installedFonts.isEmpty) {
    return const FontRegionInference(available: false);
  }
  final normalized = {for (final f in installedFonts) f.trim().toLowerCase()};
  final matches = <({FontRegionRule rule, List<String> matched, int ratio})>[];
  for (final rule in fontRegionRules) {
    final hitFonts = [
      for (final candidate in rule.fonts)
        if (normalized.contains(candidate.toLowerCase())) candidate,
    ];
    if (hitFonts.isEmpty) {
      continue;
    }
    final ratio = ((hitFonts.length / rule.fonts.length) * 100).round();
    matches.add((rule: rule, matched: hitFonts, ratio: ratio));
  }
  if (matches.isEmpty) {
    return const FontRegionInference(available: true);
  }
  matches.sort((a, b) {
    final hitCmp = b.matched.length.compareTo(a.matched.length);
    return hitCmp != 0 ? hitCmp : b.ratio.compareTo(a.ratio);
  });
  final topHitCount = matches.first.matched.length;
  final topTies = [
    for (final m in matches)
      if (m.matched.length == topHitCount) m,
  ];
  final singleTop = topTies.length == 1 ? topTies.first : null;
  final restrictedHit = topTies.any(
    (m) =>
        m.rule.countryCode != null &&
        claudeUnsupportedCountries.contains(m.rule.countryCode),
  );
  final ipCode = ipCountryCode?.trim().toUpperCase();
  final consistent =
      singleTop != null &&
          singleTop.rule.countryCode != null &&
          ipCode != null &&
          ipCode.isNotEmpty
      ? singleTop.rule.countryCode == ipCode
      : null;

  return FontRegionInference(
    available: true,
    matchedFonts: topTies.first.matched,
    topRegionCode: singleTop?.rule.countryCode,
    topRegionName: topTies.map((m) => m.rule.regionName).join(' / '),
    restrictedHint: restrictedHit,
    ambiguous: topTies.length > 1,
    consistentWithIp: consistent,
  );
}
