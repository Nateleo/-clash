import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:fl_clash/common/system_fonts.dart';
import 'package:flutter/foundation.dart';

import 'claude_env_models.dart';
import 'claude_region_policy.dart';
import 'desktop/system_timezone.dart';

const _emojiFonts = <String>{
  'apple color emoji',
  'segoe ui emoji',
  'noto color emoji',
  'twemoji',
  'twemoji mozilla',
};

const _cnBrandKeywords = <String>[
  'huawei',
  'honor',
  'xiaomi',
  'redmi',
  'poco',
  'oppo',
  'realme',
  'oneplus',
  'vivo',
  'iqoo',
  'meizu',
  'zte',
  'nubia',
  'lenovo',
  'harmonyos',
];

Future<LocalEnvironmentInfo> collectLocalEnvironment({
  ExitIpInfo? primaryExit,
  Future<List<String>> Function()? fontReader,
  Future<({String name, int offsetMinutes})?> Function()? timezoneReader,
}) async {
  final fonts = await (fontReader ?? loadSystemFontFamilies)();
  final fontInference = inferFontRegion(fonts, primaryExit?.countryCode);
  final freshTz = await (timezoneReader ?? readFreshOsTimezone)();
  final tzOffsetMinutes =
      freshTz?.offsetMinutes ?? DateTime.now().timeZoneOffset.inMinutes;
  final tzName = (freshTz?.name.isNotEmpty == true)
      ? freshTz!.name
      : await _resolveTimezoneName();
  final tzConsistent = isTimezoneConsistentWithIp(
    localTimezoneName: tzName,
    localOffsetMinutes: tzOffsetMinutes,
    ipTimezoneName: primaryExit?.timezone,
    ipOffsetMinutes: primaryExit?.timezoneOffsetMinutes,
    ipCountryCode: primaryExit?.countryCode,
  );
  final tzRestricted = isTimezoneInRestrictedRegion(
    timezoneName: tzName,
    offsetMinutes: tzOffsetMinutes,
  );

  final locales = _readLocales();
  final simplifiedCn = _hasSimplifiedChineseLocale(locales);
  final langConsistent = isLanguageConsistentWithCountry(
    locales,
    primaryExit?.countryCode,
  );

  final brand = await _readDeviceBrand();
  final cnBrand =
      brand != null &&
      _cnBrandKeywords.any((kw) => brand.toLowerCase().contains(kw));
  final emojiRendered = _hasEmojiFont(fonts);

  final gpuRenderer = await _readGpuRenderer();
  final canvasFp = await _computeCanvasFingerprint();
  final osSummary = _buildOsSummary();
  final webglFp = _fnv1a32Hex('$osSummary|$gpuRenderer|Impeller/Skia');

  return LocalEnvironmentInfo(
    collected: true,
    cnBrowserOrWebView: false,
    cnDeviceBrand: cnBrand,
    deviceBrandLabel: brand,
    fontInference: fontInference,
    simplifiedChineseLocale: simplifiedCn,
    locales: locales,
    languageConsistent: langConsistent,
    emojiFlagRendered: emojiRendered,
    timezoneName: tzName,
    timezoneOffsetMinutes: tzOffsetMinutes,
    timezoneConsistent: tzConsistent,
    timezoneInRestrictedRegion: tzRestricted,
    osPlatformSummary: osSummary,
    cookieEnabled: true,
    gpuRenderer: gpuRenderer,
    canvasFingerprint: canvasFp,
    webglFingerprint: webglFp,
  );
}

List<String> _readLocales() {
  final platformLocales = PlatformDispatcher.instance.locales;
  if (platformLocales.isNotEmpty) {
    return [for (final l in platformLocales) l.toLanguageTag()];
  }
  final fallback = Platform.localeName.replaceAll('_', '-');
  return fallback.isEmpty ? const ['en-US'] : [fallback];
}

bool _hasSimplifiedChineseLocale(List<String> locales) {
  for (final locale in locales) {
    final lower = locale.toLowerCase();
    if (lower == 'zh' ||
        lower.startsWith('zh-cn') ||
        lower.startsWith('zh-hans') ||
        lower.startsWith('zh-sg')) {
      return true;
    }
  }
  return false;
}

bool _hasEmojiFont(List<String> fonts) {
  if (fonts.isEmpty) {
    return !Platform.isWindows && !Platform.isLinux;
  }
  return fonts.any((f) => _emojiFonts.contains(f.trim().toLowerCase()));
}

Future<String> _resolveTimezoneName() async {
  final envTz = Platform.environment['TZ'];
  if (envTz != null && envTz.trim().isNotEmpty) {
    return envTz.trim();
  }
  if (Platform.isMacOS || Platform.isLinux) {
    try {
      final link = await Link('/etc/localtime').target();
      const marker = 'zoneinfo/';
      final idx = link.indexOf(marker);
      if (idx >= 0) {
        return link.substring(idx + marker.length);
      }
    } catch (_) {}
  }
  return DateTime.now().timeZoneName;
}

Future<String?> _readDeviceBrand() async {
  if (Platform.isMacOS) {
    return 'Apple Mac';
  }
  if (Platform.isAndroid) {
    try {
      final res = await Process.run('getprop', [
        'ro.product.manufacturer',
      ]).timeout(const Duration(seconds: 2));
      final out = (res.stdout as String).trim();
      if (out.isNotEmpty) {
        return out;
      }
    } catch (_) {}
  }
  return null;
}

Future<String> _readGpuRenderer() async {
  if (Platform.isMacOS) {
    try {
      final res = await Process.run('sysctl', [
        '-n',
        'machdep.cpu.brand_string',
      ]).timeout(const Duration(seconds: 2));
      final cpu = (res.stdout as String).trim();
      if (cpu.isNotEmpty) {
        return 'Metal ($cpu)';
      }
    } catch (_) {}
    return 'Metal Renderer (Apple)';
  }
  if (Platform.isWindows) {
    return 'Direct3D / ANGLE (Windows)';
  }
  if (Platform.isAndroid) {
    return 'Vulkan / OpenGL ES (Android)';
  }
  if (Platform.isLinux) {
    return 'OpenGL / Vulkan (Linux)';
  }
  return 'Flutter Native Renderer';
}

String _buildOsSummary() {
  final os = switch (Platform.operatingSystem) {
    'macos' => 'macOS',
    'windows' => 'Windows',
    'linux' => 'Linux',
    'android' => 'Android',
    _ => Platform.operatingSystem,
  };
  return '$os / FlClash Native (${Platform.numberOfProcessors} 线程)';
}

Future<String> _computeCanvasFingerprint() async {
  try {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    final paint = ui.Paint()..color = const ui.Color(0xFFD97757);
    canvas.drawRect(const ui.Rect.fromLTWH(2, 2, 116, 26), paint);
    final linePaint = ui.Paint()
      ..color = const ui.Color(0xFF1A7F37)
      ..strokeWidth = 2
      ..style = ui.PaintingStyle.stroke;
    canvas.drawCircle(const ui.Offset(60, 15), 10, linePaint);
    final picture = recorder.endRecording();
    final image = await picture.toImage(120, 30);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    picture.dispose();
    image.dispose();
    if (byteData == null) {
      return _fnv1a32Hex('${Platform.operatingSystem}|${Platform.version}');
    }
    return _fnv1a32BytesHex(byteData.buffer.asUint8List());
  } catch (_) {
    return _fnv1a32Hex('${Platform.operatingSystem}|${Platform.version}');
  }
}

String _fnv1a32Hex(String input) {
  return _fnv1a32BytesHex(Uint8List.fromList(input.codeUnits));
}

String _fnv1a32BytesHex(Uint8List bytes) {
  var hash = 0x811C9DC5;
  for (final b in bytes) {
    hash ^= b;
    hash = (hash * 0x01000193) & 0xFFFFFFFF;
  }
  return hash.toRadixString(16).toUpperCase().padLeft(8, '0');
}
