import 'package:fl_clash/features/claude_env/claude_region_policy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'isClaudeRegionSupported distinguishes supported and blocked regions',
    () {
      expect(isClaudeRegionSupported('US'), isTrue);
      expect(isClaudeRegionSupported('jp'), isTrue);
      expect(isClaudeRegionSupported('SG'), isTrue);
      expect(isClaudeRegionSupported('TW'), isTrue);
      expect(isClaudeRegionSupported('CN'), isFalse);
      expect(isClaudeRegionSupported('hk'), isFalse);
      expect(isClaudeRegionSupported('MO'), isFalse);
      expect(isClaudeRegionSupported('RU'), isFalse);
      expect(isClaudeRegionSupported(null), isNull);
      expect(isClaudeRegionSupported(''), isNull);
    },
  );

  test('countryFlagEmoji and countryDisplayName format ISO codes', () {
    expect(countryFlagEmoji('US'), '🇺🇸');
    expect(countryFlagEmoji('jp'), '🇯🇵');
    expect(countryFlagEmoji('invalid'), '🌐');
    expect(countryDisplayName('US'), '美国');
    expect(countryDisplayName('ZZ', fallback: 'Nowhere'), 'Nowhere');
  });

  test('language and timezone consistency checks match IP region', () {
    expect(isLanguageConsistentWithCountry(['en-US', 'zh-CN'], 'US'), isTrue);
    expect(isLanguageConsistentWithCountry(['zh-CN', 'en'], 'US'), isFalse);
    expect(isLanguageConsistentWithCountry(['ja-JP'], 'JP'), isTrue);

    expect(
      isTimezoneConsistentWithIp(
        localTimezoneName: 'Asia/Shanghai',
        localOffsetMinutes: 480,
        ipTimezoneName: 'America/Los_Angeles',
        ipOffsetMinutes: -480,
        ipCountryCode: 'US',
      ),
      isFalse,
    );
    expect(
      isTimezoneConsistentWithIp(
        localTimezoneName: 'America/Los_Angeles',
        localOffsetMinutes: -480,
        ipTimezoneName: 'America/Los_Angeles',
        ipOffsetMinutes: -480,
        ipCountryCode: 'US',
      ),
      isTrue,
    );
    expect(
      isTimezoneInRestrictedRegion(
        timezoneName: 'Asia/Shanghai',
        offsetMinutes: 480,
      ),
      isTrue,
    );
    expect(
      isTimezoneInRestrictedRegion(
        timezoneName: 'America/Los_Angeles',
        offsetMinutes: -480,
      ),
      isFalse,
    );
  });

  test('inferFontRegion flags restricted region fonts accurately', () {
    final cnInference = inferFontRegion([
      'Arial',
      'PingFang SC',
      'Hiragino Sans GB',
      'STSong',
      'SimSun',
    ], 'US');
    expect(cnInference.available, isTrue);
    expect(cnInference.topRegionCode, 'CN');
    expect(cnInference.restrictedHint, isTrue);
    expect(cnInference.consistentWithIp, isFalse);

    final jpInference = inferFontRegion([
      'Arial',
      'Yu Gothic',
      'Hiragino Kaku Gothic Pro',
      'Meiryo',
    ], 'JP');
    expect(jpInference.available, isTrue);
    expect(jpInference.topRegionCode, 'JP');
    expect(jpInference.restrictedHint, isFalse);
    expect(jpInference.consistentWithIp, isTrue);
  });
}
