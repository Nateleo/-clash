import 'package:fl_clash/features/claude_env/desktop/location_card.dart';
import 'package:fl_clash/features/claude_env/desktop/location_controller.dart';
import 'package:fl_clash/features/claude_env/desktop/network_check.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/test_app.dart';

class _Session extends LocationController {
  final calls = <String>[];
  bool missing = false;
  SetupIssue? get issue => state.issue;

  @override
  LocationState build() => const LocationState(SessionPhase.idle);

  @override
  Future<void> configure() async {
    calls.add('configure');
    state = const LocationState(SessionPhase.ready);
  }

  @override
  Future<void> launchChrome() async {
    calls.add('chrome');
    state = missing
        ? const LocationState(SessionPhase.idle, issue: SetupIssue.browser)
        : const LocationState(SessionPhase.active);
  }

  @override
  Future<void> stop() async {
    calls.add('stop');
    state = const LocationState(SessionPhase.idle);
  }
}

void main() {
  Future<_Session> render(WidgetTester tester, [String language = 'en']) async {
    final session = _Session();
    await tester.pumpWidget(
      TestApp(
        locale: Locale(language),
        overrides: [locationControllerProvider.overrideWith(() => session)],
        child: const SingleChildScrollView(child: LocationCard()),
      ),
    );
    await tester.pumpAndSettle();
    return session;
  }

  testWidgets('Chinese controls show only the three actions', (tester) async {
    await render(tester, 'zh');
    for (final label in ['一键配置环境', '启动 AI 专用 Chrome', '一键取消配置']) {
      expect(find.text(label), findsOneWidget);
    }
    for (final label in ['Chrome 专用窗口', '网络设置', '系统其他环境设置', '虚拟网卡']) {
      expect(find.textContaining(label), findsNothing);
    }
  });

  testWidgets('configure first or launch Chrome directly, then close', (
    tester,
  ) async {
    final session = await render(tester);
    final launch = find.text('Launch AI Chrome');
    expect(launch, findsOneWidget);
    await tester.tap(find.text('Configure environment'));
    await tester.pumpAndSettle();
    expect(find.text('Environment configured'), findsOneWidget);
    await tester.tap(launch);
    await tester.pumpAndSettle();
    expect(find.text('Environment configured'), findsOneWidget);
    await tester.tap(find.text('Cancel configuration'));
    await tester.pumpAndSettle();
    await tester.tap(launch);
    await tester.pumpAndSettle();
    expect(session.calls, ['configure', 'chrome', 'stop', 'chrome']);
  });

  testWidgets('missing Chrome shows a specific error on a narrow screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 550);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final session = await render(tester)
      ..missing = true;
    final launch = find.text('Launch AI Chrome');
    await tester.ensureVisible(launch);
    await tester.tap(launch);
    await tester.pumpAndSettle();
    expect(session.issue, SetupIssue.browser);
    expect(session.calls, ['chrome']);
    expect(tester.takeException(), isNull);
  });
}
