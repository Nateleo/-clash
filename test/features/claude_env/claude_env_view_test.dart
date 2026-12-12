import 'package:fl_clash/features/claude_env/claude_env.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/test_app.dart';

class _StubClaudeEnvNotifier extends ClaudeEnvNotifier {
  _StubClaudeEnvNotifier(this._initial);

  final ClaudeEnvState _initial;

  @override
  ClaudeEnvState build() => _initial;

  @override
  Future<void> runFullScan() async {}

  void emitState(ClaudeEnvState next) {
    state = next;
  }
}

ClaudeEnvState _completedState({
  required int score,
  required bool regionRestricted,
}) {
  return ClaudeEnvState(
    isScanning: false,
    hasScanned: true,
    scanEpoch: 1,
    siteExit: const ExitEndpointSlot(
      state: ProbeLoadState.ready,
      info: ExitIpInfo(
        ip: '38.244.27.19',
        countryCode: 'US',
        countryName: '美国',
        city: 'Los Angeles',
      ),
    ),
    assessment: ClaudeRiskAssessment(
      score: score,
      grade: ClaudeRiskGrade.fromScore(score),
      regionRestricted: regionRestricted,
      determined: true,
      includeLocalEnvironment: true,
      factors: const [
        ClaudeRiskFactor(
          message: '本次检测未发现明显风险因素。',
          kind: ClaudeRiskFactorKind.clear,
        ),
      ],
      summary: '风险分 $score',
    ),
  );
}

void main() {
  testWidgets('shows usable popup only when scan completes with score < 10', (
    tester,
  ) async {
    final notifier = _StubClaudeEnvNotifier(
      const ClaudeEnvState(isScanning: true, hasScanned: true, scanEpoch: 1),
    );

    await tester.pumpWidget(
      TestApp(
        wrapInProviderScope: true,
        overrides: [claudeEnvProvider.overrideWith(() => notifier)],
        child: const ClaudeEnvView(),
      ),
    );
    await tester.pump();

    expect(find.text('Claude AI 风险评分 (Risk Score)'), findsOneWidget);
    expect(find.text('Claude AI 各系统当前的运行状态'), findsOneWidget);
    expect(find.text('Claude 封号风险矩阵'), findsNothing);
    expect(find.text('常见问题'), findsNothing);

    notifier.emitState(_completedState(score: 6, regionRestricted: false));
    await tester.pumpAndSettle();

    expect(find.text('环境检测通过 · 可以使用 Claude'), findsOneWidget);
  });

  testWidgets('does not show usable popup when score >= 10', (tester) async {
    final notifier = _StubClaudeEnvNotifier(
      const ClaudeEnvState(isScanning: true, hasScanned: true, scanEpoch: 1),
    );

    await tester.pumpWidget(
      TestApp(
        wrapInProviderScope: true,
        overrides: [claudeEnvProvider.overrideWith(() => notifier)],
        child: const ClaudeEnvView(),
      ),
    );
    await tester.pump();

    notifier.emitState(_completedState(score: 15, regionRestricted: false));
    await tester.pumpAndSettle();

    expect(find.text('环境检测通过 · 可以使用 Claude'), findsNothing);
  });
}
