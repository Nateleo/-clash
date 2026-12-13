import 'package:fl_clash/features/claude_env/desktop/location_card.dart';
import 'package:fl_clash/features/claude_env/desktop/location_controller.dart';
import 'package:fl_clash/features/claude_env/desktop/network_check.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/test_app.dart';

class _Session extends LocationController {
  final calls = <String>[];
  bool missing = false;

  @override
  LocationState build() => const LocationState(SessionPhase.idle);

  @override
  Future<void> configure() async {
    calls.add('configure');
    state = const LocationState(SessionPhase.ready, summary: 'Tokyo');
  }

  @override
  Future<void> launchChrome() async {
    calls.add('chrome');
    state = missing
        ? const LocationState(SessionPhase.idle, issue: SetupIssue.browser)
        : const LocationState(SessionPhase.active, summary: 'Asia/Tokyo');
  }

  @override
  Future<void> stop() async {
    calls.add('stop');
    state = const LocationState(SessionPhase.idle);
  }
}

void main() {
  Future<_Session> render(WidgetTester tester) async {
    final session = _Session();
    await tester.pumpWidget(
      TestApp(
        locale: const Locale('en'),
        overrides: [locationControllerProvider.overrideWith(() => session)],
        child: const SingleChildScrollView(child: LocationCard()),
      ),
    );
    await tester.pumpAndSettle();
    return session;
  }

  testWidgets('configure first or launch Chrome directly, then close', (
    tester,
  ) async {
    final session = await render(tester);
    final launch = find.text('Launch Chrome');
    expect(launch, findsOneWidget);
    await tester.tap(find.text('Configure environment'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Tokyo'), findsOneWidget);
    await tester.tap(launch);
    await tester.pumpAndSettle();
    expect(find.text('Asia/Tokyo'), findsOneWidget);
    await tester.tap(find.text('Close and restore'));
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
    final launch = find.text('Launch Chrome');
    await tester.ensureVisible(launch);
    await tester.tap(launch);
    await tester.pumpAndSettle();
    expect(find.textContaining('Google Chrome was not found'), findsWidgets);
    expect(session.calls, ['chrome']);
    expect(tester.takeException(), isNull);
  });
}
