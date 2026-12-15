import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'network_check.dart';

final _ianaZonePattern = RegExp(r'^[A-Za-z_]+(?:/[A-Za-z0-9_+-]+){1,2}$');
final _windowsZonePattern = RegExp(r'^[A-Za-z0-9 ._+-]{2,64}$');

const ianaToWindowsTimezone = <String, String>{
  'Pacific/Honolulu': 'Hawaiian Standard Time',
  'America/Anchorage': 'Alaskan Standard Time',
  'America/Juneau': 'Alaskan Standard Time',
  'America/Los_Angeles': 'Pacific Standard Time',
  'America/Vancouver': 'Pacific Standard Time',
  'America/Tijuana': 'Pacific Standard Time (Mexico)',
  'America/Phoenix': 'US Mountain Standard Time',
  'America/Denver': 'Mountain Standard Time',
  'America/Edmonton': 'Mountain Standard Time',
  'America/Chicago': 'Central Standard Time',
  'America/Winnipeg': 'Central Standard Time',
  'America/Mexico_City': 'Central Standard Time (Mexico)',
  'America/New_York': 'Eastern Standard Time',
  'America/Detroit': 'Eastern Standard Time',
  'America/Toronto': 'Eastern Standard Time',
  'America/Montreal': 'Eastern Standard Time',
  'America/Indiana/Indianapolis': 'US Eastern Standard Time',
  'America/Halifax': 'Atlantic Standard Time',
  'America/St_Johns': 'Newfoundland Standard Time',
  'America/Sao_Paulo': 'E. South America Standard Time',
  'America/Argentina/Buenos_Aires': 'Argentina Standard Time',
  'America/Santiago': 'Pacific SA Standard Time',
  'America/Bogota': 'SA Pacific Standard Time',
  'America/Lima': 'SA Pacific Standard Time',
  'UTC': 'UTC',
  'Etc/UTC': 'UTC',
  'Atlantic/Reykjavik': 'Greenwich Standard Time',
  'Europe/London': 'GMT Standard Time',
  'Europe/Dublin': 'GMT Standard Time',
  'Europe/Lisbon': 'GMT Standard Time',
  'Europe/Paris': 'Romance Standard Time',
  'Europe/Brussels': 'Romance Standard Time',
  'Europe/Madrid': 'Romance Standard Time',
  'Europe/Amsterdam': 'W. Europe Standard Time',
  'Europe/Berlin': 'W. Europe Standard Time',
  'Europe/Zurich': 'W. Europe Standard Time',
  'Europe/Vienna': 'W. Europe Standard Time',
  'Europe/Rome': 'W. Europe Standard Time',
  'Europe/Stockholm': 'W. Europe Standard Time',
  'Europe/Oslo': 'W. Europe Standard Time',
  'Europe/Copenhagen': 'Romance Standard Time',
  'Europe/Warsaw': 'Central European Standard Time',
  'Europe/Prague': 'Central Europe Standard Time',
  'Europe/Budapest': 'Central Europe Standard Time',
  'Europe/Belgrade': 'Central Europe Standard Time',
  'Europe/Athens': 'GTB Standard Time',
  'Europe/Bucharest': 'GTB Standard Time',
  'Europe/Sofia': 'FLE Standard Time',
  'Europe/Helsinki': 'FLE Standard Time',
  'Europe/Kyiv': 'FLE Standard Time',
  'Europe/Kiev': 'FLE Standard Time',
  'Europe/Riga': 'FLE Standard Time',
  'Europe/Tallinn': 'FLE Standard Time',
  'Europe/Vilnius': 'FLE Standard Time',
  'Europe/Istanbul': 'Turkey Standard Time',
  'Europe/Moscow': 'Russian Standard Time',
  'Europe/Minsk': 'Belarus Standard Time',
  'Africa/Cairo': 'Egypt Standard Time',
  'Africa/Johannesburg': 'South Africa Standard Time',
  'Asia/Jerusalem': 'Israel Standard Time',
  'Asia/Tel_Aviv': 'Israel Standard Time',
  'Asia/Dubai': 'Arabian Standard Time',
  'Asia/Riyadh': 'Arab Standard Time',
  'Asia/Karachi': 'Pakistan Standard Time',
  'Asia/Kolkata': 'India Standard Time',
  'Asia/Calcutta': 'India Standard Time',
  'Asia/Dhaka': 'Bangladesh Standard Time',
  'Asia/Bangkok': 'SE Asia Standard Time',
  'Asia/Ho_Chi_Minh': 'SE Asia Standard Time',
  'Asia/Saigon': 'SE Asia Standard Time',
  'Asia/Jakarta': 'SE Asia Standard Time',
  'Asia/Singapore': 'Singapore Standard Time',
  'Asia/Kuala_Lumpur': 'Singapore Standard Time',
  'Asia/Manila': 'Singapore Standard Time',
  'Asia/Shanghai': 'China Standard Time',
  'Asia/Chongqing': 'China Standard Time',
  'Asia/Beijing': 'China Standard Time',
  'Asia/Hong_Kong': 'China Standard Time',
  'Asia/Macau': 'China Standard Time',
  'Asia/Taipei': 'Taipei Standard Time',
  'Asia/Tokyo': 'Tokyo Standard Time',
  'Asia/Seoul': 'Korea Standard Time',
  'Australia/Perth': 'W. Australia Standard Time',
  'Australia/Darwin': 'AUS Central Standard Time',
  'Australia/Adelaide': 'Cen. Australia Standard Time',
  'Australia/Brisbane': 'E. Australia Standard Time',
  'Australia/Sydney': 'AUS Eastern Standard Time',
  'Australia/Melbourne': 'AUS Eastern Standard Time',
  'Australia/Hobart': 'Tasmania Standard Time',
  'Pacific/Auckland': 'New Zealand Standard Time',
};

const windowsToIanaTimezone = <String, String>{
  'Hawaiian Standard Time': 'Pacific/Honolulu',
  'Alaskan Standard Time': 'America/Anchorage',
  'Pacific Standard Time': 'America/Los_Angeles',
  'Pacific Standard Time (Mexico)': 'America/Tijuana',
  'US Mountain Standard Time': 'America/Phoenix',
  'Mountain Standard Time': 'America/Denver',
  'Central Standard Time': 'America/Chicago',
  'Central Standard Time (Mexico)': 'America/Mexico_City',
  'Eastern Standard Time': 'America/New_York',
  'US Eastern Standard Time': 'America/Indiana/Indianapolis',
  'Atlantic Standard Time': 'America/Halifax',
  'Newfoundland Standard Time': 'America/St_Johns',
  'E. South America Standard Time': 'America/Sao_Paulo',
  'Argentina Standard Time': 'America/Argentina/Buenos_Aires',
  'Pacific SA Standard Time': 'America/Santiago',
  'SA Pacific Standard Time': 'America/Bogota',
  'UTC': 'UTC',
  'Greenwich Standard Time': 'Atlantic/Reykjavik',
  'GMT Standard Time': 'Europe/London',
  'Romance Standard Time': 'Europe/Paris',
  'W. Europe Standard Time': 'Europe/Berlin',
  'Central European Standard Time': 'Europe/Warsaw',
  'Central Europe Standard Time': 'Europe/Prague',
  'GTB Standard Time': 'Europe/Athens',
  'FLE Standard Time': 'Europe/Helsinki',
  'Turkey Standard Time': 'Europe/Istanbul',
  'Russian Standard Time': 'Europe/Moscow',
  'Belarus Standard Time': 'Europe/Minsk',
  'Egypt Standard Time': 'Africa/Cairo',
  'South Africa Standard Time': 'Africa/Johannesburg',
  'Israel Standard Time': 'Asia/Jerusalem',
  'Arabian Standard Time': 'Asia/Dubai',
  'Arab Standard Time': 'Asia/Riyadh',
  'Pakistan Standard Time': 'Asia/Karachi',
  'India Standard Time': 'Asia/Kolkata',
  'Bangladesh Standard Time': 'Asia/Dhaka',
  'SE Asia Standard Time': 'Asia/Bangkok',
  'Singapore Standard Time': 'Asia/Singapore',
  'China Standard Time': 'Asia/Shanghai',
  'Taipei Standard Time': 'Asia/Taipei',
  'Tokyo Standard Time': 'Asia/Tokyo',
  'Korea Standard Time': 'Asia/Seoul',
  'W. Australia Standard Time': 'Australia/Perth',
  'AUS Central Standard Time': 'Australia/Darwin',
  'Cen. Australia Standard Time': 'Australia/Adelaide',
  'E. Australia Standard Time': 'Australia/Brisbane',
  'AUS Eastern Standard Time': 'Australia/Sydney',
  'Tasmania Standard Time': 'Australia/Hobart',
  'New Zealand Standard Time': 'Pacific/Auckland',
};

String? resolveWindowsTimezone(String ianaZone) =>
    ianaToWindowsTimezone[ianaZone.trim()];

String? canonicalIanaForWindowsTimezone(String windowsId) =>
    windowsToIanaTimezone[windowsId.trim()];

int? parseDateOffsetMinutes(String raw) {
  final match = RegExp(r'^([+-])(\d{2})(\d{2})$').firstMatch(raw.trim());
  if (match == null) return null;
  final sign = match[1] == '-' ? -1 : 1;
  final hours = int.parse(match[2]!);
  final mins = int.parse(match[3]!);
  return sign * (hours * 60 + mins);
}

Future<({String name, int offsetMinutes})?> readFreshOsTimezone() async {
  try {
    if (Platform.isMacOS || Platform.isLinux) {
      var zone = '';
      try {
        final link = await Link('/etc/localtime').target();
        const marker = 'zoneinfo/';
        final idx = link.indexOf(marker);
        if (idx >= 0) {
          zone = link.substring(idx + marker.length).trim();
        }
      } catch (_) {}
      final res = await Process.run('/bin/date', [
        '+%z',
      ]).timeout(const Duration(seconds: 2));
      if (res.exitCode != 0) return null;
      final offset = parseDateOffsetMinutes(res.stdout as String);
      if (offset == null) return null;
      return (name: zone, offsetMinutes: offset);
    }
    if (Platform.isWindows) {
      final root = Platform.environment['SystemRoot'];
      if (root == null || root.isEmpty) return null;
      final res = await Process.run(
        '$root\\System32\\WindowsPowerShell\\v1.0\\powershell.exe',
        const [
          '-NoProfile',
          '-NonInteractive',
          '-Command',
          r'[Console]::OutputEncoding=[Text.UTF8Encoding]::new($false); $t=[TimeZoneInfo]::Local; Write-Output ($t.Id + "|" + [int]$t.GetUtcOffset([DateTimeOffset]::Now).TotalMinutes)',
        ],
      ).timeout(const Duration(seconds: 3));
      if (res.exitCode != 0) return null;
      final parts = (res.stdout as String).trim().split('|');
      if (parts.length != 2) return null;
      final offset = int.tryParse(parts[1].trim());
      if (offset == null) return null;
      final winId = parts[0].trim();
      return (
        name: canonicalIanaForWindowsTimezone(winId) ?? winId,
        offsetMinutes: offset,
      );
    }
  } catch (_) {}
  return null;
}

typedef TimezoneSnapshot = ({
  String originalZone,
  bool wasAutoEnabled,
  String appliedZone,
});

class SystemTimezone {
  TimezoneSnapshot? _saved;

  TimezoneSnapshot? get saved => _saved;

  bool get isWindowsHost => Platform.isWindows;

  bool get isMacHost => Platform.isMacOS;

  Future<void> apply(String targetIanaZone) async {
    final normalized = targetIanaZone.trim();
    if (!_ianaZonePattern.hasMatch(normalized)) {
      throw SetupIssue.timezone;
    }
    if (isWindowsHost) {
      final winId = resolveWindowsTimezone(normalized);
      if (winId == null || !_windowsZonePattern.hasMatch(winId)) {
        throw SetupIssue.timezone;
      }
      final current = await readCurrentZone();
      if (current == null || !_windowsZonePattern.hasMatch(current)) {
        throw SetupIssue.timezone;
      }
      if (current == winId) return;
      _saved = (
        originalZone: current,
        wasAutoEnabled: false,
        appliedZone: winId,
      );
      try {
        await writeZone(winId);
        final applied = await readCurrentZone();
        if (applied != winId) throw SetupIssue.timezone;
      } catch (_) {
        _saved = null;
        rethrow;
      }
      return;
    }
    if (!isMacHost) return;
    final current = await readCurrentZone();
    if (current == null || !_ianaZonePattern.hasMatch(current)) {
      throw SetupIssue.timezone;
    }
    final auto = await readMacAutoTimezone();
    if (current == normalized && !auto) return;
    _saved = (
      originalZone: current,
      wasAutoEnabled: auto,
      appliedZone: normalized,
    );
    try {
      await writeZone(normalized, macAutoTimezone: false);
      final applied = await readCurrentZone();
      if (applied != normalized) throw SetupIssue.timezone;
    } catch (_) {
      _saved = null;
      rethrow;
    }
  }

  Future<void> restore() async {
    final snapshot = _saved;
    if (snapshot == null) return;
    if (isWindowsHost) {
      final current = await readCurrentZone();
      if (current == snapshot.appliedZone) {
        await writeZone(snapshot.originalZone);
        if (await readCurrentZone() != snapshot.originalZone) {
          throw SetupIssue.restore;
        }
      }
      _saved = null;
      return;
    }
    if (!isMacHost) {
      _saved = null;
      return;
    }
    final current = await readCurrentZone();
    if (current == snapshot.appliedZone || snapshot.wasAutoEnabled) {
      await writeZone(
        snapshot.originalZone,
        macAutoTimezone: snapshot.wasAutoEnabled,
      );
      final after = await readCurrentZone();
      if (!snapshot.wasAutoEnabled && after != snapshot.originalZone) {
        throw SetupIssue.restore;
      }
    }
    _saved = null;
  }

  Future<String?> readCurrentZone() async {
    if (isWindowsHost) {
      final out = await _runChecked('tzutil', const ['/g']);
      return out.trim();
    }
    if (isMacHost) {
      try {
        final link = await Link('/etc/localtime').target();
        const marker = 'zoneinfo/';
        final idx = link.indexOf(marker);
        return idx >= 0 ? link.substring(idx + marker.length).trim() : null;
      } catch (_) {
        return null;
      }
    }
    return null;
  }

  Future<bool> readMacAutoTimezone() async {
    if (!isMacHost) return false;
    try {
      final res = await Process.run('/usr/bin/defaults', const [
        'read',
        '/Library/Preferences/com.apple.timezone.auto',
        'Active',
      ]).timeout(const Duration(seconds: 5));
      return res.exitCode == 0 && (res.stdout as String).trim() == '1';
    } catch (_) {
      return false;
    }
  }

  Future<void> writeZone(String zone, {bool? macAutoTimezone}) async {
    if (isWindowsHost) {
      if (!_windowsZonePattern.hasMatch(zone)) throw SetupIssue.timezone;
      final res = await Process.run('tzutil', [
        '/s',
        zone,
      ]).timeout(const Duration(seconds: 8));
      if (res.exitCode == 0 && await readCurrentZone() == zone) return;
      final root = Platform.environment['SystemRoot'];
      if (root == null || root.isEmpty) throw SetupIssue.timezone;
      final elevated = await Process.run(
        '$root\\System32\\WindowsPowerShell\\v1.0\\powershell.exe',
        const [
          '-NoProfile',
          '-NonInteractive',
          '-Command',
          r'''Start-Process -FilePath tzutil.exe -ArgumentList '/s', ('"' + $env:FL_TZ_ID + '"') -Verb RunAs -Wait -WindowStyle Hidden''',
        ],
        environment: {'FL_TZ_ID': zone},
      ).timeout(const Duration(seconds: 20));
      if (elevated.exitCode != 0) throw SetupIssue.timezone;
      return;
    }
    if (isMacHost) {
      if (!_ianaZonePattern.hasMatch(zone)) throw SetupIssue.timezone;
      final autoFlag = macAutoTimezone == true ? 'YES' : 'NO';
      final shell = macAutoTimezone == null
          ? "/usr/sbin/systemsetup -settimezone '$zone'"
          : "/usr/bin/defaults write /Library/Preferences/com.apple.timezone.auto Active -bool $autoFlag && /usr/sbin/systemsetup -settimezone '$zone'";
      final res = await Process.run('/usr/bin/osascript', [
        '-e',
        'do shell script "$shell" with administrator privileges',
      ]).timeout(const Duration(seconds: 30));
      if (res.exitCode != 0) throw SetupIssue.timezone;
    }
  }

  Future<String> _runChecked(String executable, List<String> args) async {
    final process = await Process.start(executable, args);
    unawaited(process.stderr.drain<void>());
    final output = process.stdout
        .transform(const Utf8Decoder(allowMalformed: true))
        .join();
    try {
      final result = await output.timeout(const Duration(seconds: 8));
      if (await process.exitCode != 0) throw SetupIssue.timezone;
      return result;
    } on TimeoutException {
      process.kill();
      rethrow;
    }
  }
}
