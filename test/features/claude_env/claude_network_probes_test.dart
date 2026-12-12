import 'package:fl_clash/features/claude_env/claude_network_probes.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parseCdnCgiTrace extracts key-value fields cleanly', () {
    const raw = '''
fl=123f45
h=claude.ai
ip=38.244.27.19
ts=1797045758.123
loc=US
colo=LAX
''';
    final parsed = parseCdnCgiTrace(raw);
    expect(parsed['ip'], '38.244.27.19');
    expect(parsed['loc'], 'US');
    expect(parsed['colo'], 'LAX');
  });

  test('maskClaudeIp masks middle segments of IPv4 and IPv6', () {
    expect(maskClaudeIp('38.244.27.19'), '38.*.*.19');
    expect(maskClaudeIp('2606:4700:4700::1111'), '2606:*:*:1111');
    expect(maskClaudeIp(null), '--');
  });

  test('parseClaudeStatusSummary orders primary Claude components first', () {
    const json = '''
{
  "components": [
    {"id": "c1", "name": "Claude Code", "status": "operational", "uptime": "99.77"},
    {"id": "c2", "name": "claude.ai", "status": "operational", "uptime": "99.61", "days": ["#8bc34a", "#f44336"]},
    {"id": "c3", "name": "Claude API (api.anthropic.com)", "status": "degraded_performance"}
  ]
}
''';
    final list = parseClaudeStatusSummary(json);
    expect(list.length, 3);
    expect(list[0].name, 'claude.ai');
    expect(list[0].days, ['#8bc34a', '#f44336']);
    expect(list[1].name, 'Claude API (api.anthropic.com)');
    expect(list[1].statusLabel, 'Degraded');
    expect(list[2].name, 'Claude Code');
  });
}
