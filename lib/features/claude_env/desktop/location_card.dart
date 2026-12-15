import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../claude_env_provider.dart';
import '../claude_env_widgets.dart';
import 'location_controller.dart';
import 'network_check.dart';

String _failure(AppLocalizations l, SetupIssue issue, int port) =>
    switch (issue) {
      SetupIssue.stopped => l.geoStopped,
      SetupIssue.browser => l.geoBrowser,
      SetupIssue.node => l.geoNode,
      SetupIssue.permission => l.tunAuthorizationFailed,
      SetupIssue.proxy => l.geoProxy(port),
      SetupIssue.route => l.geoRoute,
      SetupIssue.probe => l.geoProbe,
      SetupIssue.location => l.geoMissing,
      SetupIssue.changed => l.geoChanged,
      SetupIssue.browserCheck => l.geoVerifyFailed,
      SetupIssue.webRtc => l.geoWebRtc,
      SetupIssue.dnsLeak => l.geoDnsLeak,
      SetupIssue.timezone => l.geoTimezone,
      SetupIssue.cleanup => l.geoCleanup,
      SetupIssue.conflict => l.geoConflict,
      SetupIssue.restore => l.geoRestore,
      SetupIssue.environment => l.geoEnvironment,
    };

class LocationCard extends ConsumerWidget {
  const LocationCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    final phase = ref.watch(locationControllerProvider.select((s) => s.phase));
    final controller = ref.read(locationControllerProvider.notifier);
    final idle = phase == SessionPhase.idle;
    final ready = phase == SessionPhase.ready;
    final closing = phase == SessionPhase.closing;
    ref.listen(locationControllerProvider, (previous, next) {
      final becameReady =
          previous?.phase == SessionPhase.network &&
          (next.phase == SessionPhase.ready ||
              next.phase == SessionPhase.checking);
      final finishedRestore =
          previous?.phase == SessionPhase.closing &&
          next.phase == SessionPhase.idle;
      if (becameReady || finishedRestore) {
        unawaited(ref.read(claudeEnvProvider.notifier).runFullScan());
      }
      final issue = next.issue;
      if (issue == null || previous?.issue == issue) return;
      final detail = next.detail.isEmpty ? '' : '\n\n${next.detail}';
      unawaited(
        dialogs.showAlert(
          title: l.geoFailure,
          message: TextSpan(text: '${_failure(l, issue, next.port)}$detail'),
        ),
      );
    });
    final firstLabel = switch (phase) {
      SessionPhase.network => l.geoNetworkCheck,
      SessionPhase.ready || SessionPhase.active => l.geoReady,
      _ => l.geoStart,
    };
    return ClaudeSurfaceCard(
      child: Wrap(
        key: ValueKey(phase),
        spacing: 10,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          FilledButton(
            onPressed: idle ? () => unawaited(controller.configure()) : null,
            child: Text(firstLabel),
          ),
          OutlinedButton(
            onPressed: idle || ready
                ? () => unawaited(controller.launchChrome())
                : null,
            child: Text(
              phase == SessionPhase.checking
                  ? l.geoChecking
                  : l.geoLaunchChrome,
            ),
          ),
          OutlinedButton(
            onPressed: idle || closing
                ? null
                : () => unawaited(controller.stop()),
            child: Text(closing ? l.geoClosing : l.geoStop),
          ),
        ],
      ),
    );
  }
}
