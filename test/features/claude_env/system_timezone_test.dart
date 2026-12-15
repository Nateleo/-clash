import 'package:fl_clash/features/claude_env/desktop/network_check.dart';
import 'package:fl_clash/features/claude_env/desktop/system_timezone.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeSystemTimezone extends SystemTimezone {
  _FakeSystemTimezone({
    required this.windows,
    required String initialZone,
    this.initialAuto = false,
  }) : currentZone = initialZone,
       autoEnabled = initialAuto;

  final bool windows;
  final bool initialAuto;
  String currentZone;
  bool autoEnabled;
  bool failNextWrite = false;
  bool ignoreWrite = false;
  final writes = <({String zone, bool? auto})>[];

  @override
  bool get isWindowsHost => windows;

  @override
  bool get isMacHost => !windows;

  @override
  Future<String?> readCurrentZone() async => currentZone;

  @override
  Future<bool> readMacAutoTimezone() async => autoEnabled;

  @override
  Future<void> writeZone(String zone, {bool? macAutoTimezone}) async {
    writes.add((zone: zone, auto: macAutoTimezone));
    if (failNextWrite) throw SetupIssue.timezone;
    if (ignoreWrite) return;
    currentZone = zone;
    if (macAutoTimezone != null) {
      autoEnabled = macAutoTimezone;
    }
  }
}

void main() {
  test('maps common Claude regions between IANA and Windows IDs', () {
    const cases = {
      'America/Los_Angeles': 'Pacific Standard Time',
      'America/New_York': 'Eastern Standard Time',
      'Asia/Tokyo': 'Tokyo Standard Time',
      'Asia/Singapore': 'Singapore Standard Time',
      'Europe/London': 'GMT Standard Time',
      'Europe/Berlin': 'W. Europe Standard Time',
      'Australia/Sydney': 'AUS Eastern Standard Time',
      'Asia/Shanghai': 'China Standard Time',
      'Asia/Hong_Kong': 'China Standard Time',
      'Asia/Taipei': 'Taipei Standard Time',
    };
    for (final entry in cases.entries) {
      expect(resolveWindowsTimezone(entry.key), entry.value);
      expect(canonicalIanaForWindowsTimezone(entry.value), isNotNull);
    }
  });

  test('parses date +%z offsets including half-hour zones', () {
    expect(parseDateOffsetMinutes('+0800'), 480);
    expect(parseDateOffsetMinutes('-0800'), -480);
    expect(parseDateOffsetMinutes('-0500'), -300);
    expect(parseDateOffsetMinutes('+0530'), 330);
    expect(parseDateOffsetMinutes('invalid'), isNull);
  });

  test(
    'Windows timezone apply and restore preserves snapshot safely',
    () async {
      final tz = _FakeSystemTimezone(
        windows: true,
        initialZone: 'China Standard Time',
      );
      await tz.apply('America/Los_Angeles');
      expect(tz.currentZone, 'Pacific Standard Time');
      expect(tz.saved?.originalZone, 'China Standard Time');
      await tz.restore();
      expect(tz.currentZone, 'China Standard Time');
      expect(tz.saved, isNull);
    },
  );

  test('macOS timezone switches off auto-timezone and restores both', () async {
    final tz = _FakeSystemTimezone(
      windows: false,
      initialZone: 'Asia/Shanghai',
      initialAuto: true,
    );
    await tz.apply('America/Los_Angeles');
    expect(tz.currentZone, 'America/Los_Angeles');
    expect(tz.autoEnabled, isFalse);
    await tz.restore();
    expect(tz.currentZone, 'Asia/Shanghai');
    expect(tz.autoEnabled, isTrue);
    expect(tz.saved, isNull);
  });

  test(
    'rejects invalid IANA zone and clears snapshot on failed write',
    () async {
      final tz = _FakeSystemTimezone(
        windows: false,
        initialZone: 'Asia/Shanghai',
      );
      await expectLater(tz.apply('Invalid;Zone'), throwsA(SetupIssue.timezone));
      tz.ignoreWrite = true;
      await expectLater(
        tz.apply('America/Los_Angeles'),
        throwsA(SetupIssue.timezone),
      );
      expect(tz.saved, isNull);
    },
  );
}
