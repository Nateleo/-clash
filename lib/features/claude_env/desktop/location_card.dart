import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../claude_env_widgets.dart';
import 'location_controller.dart';
import 'network_check.dart';

String _failure(AppLocalizations l, SetupIssue issue) => switch (issue) {
  SetupIssue.stopped => l.geoStopped,
  SetupIssue.browser => l.geoBrowser,
  SetupIssue.node => l.geoNode,
  SetupIssue.permission => l.tunAuthorizationFailed,
  SetupIssue.proxy => l.geoProxy,
  SetupIssue.route => l.geoRoute,
  SetupIssue.probe => l.geoProbe,
  SetupIssue.location => l.geoMissing,
  SetupIssue.changed => l.geoChanged,
  SetupIssue.browserCheck => l.geoVerifyFailed,
  SetupIssue.cleanup => l.geoCleanup,
  SetupIssue.conflict => l.geoConflict,
};

class LocationCard extends ConsumerWidget {
  const LocationCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    final session = ref.watch(locationControllerProvider);
    final controller = ref.read(locationControllerProvider.notifier);
    final phase = session.phase;
    final idle = phase == SessionPhase.idle;
    final active = phase == SessionPhase.active;
    final ready = phase == SessionPhase.ready;
    final title = AppTextStyle.subheadline.of(context, emphasized: true);
    final body = AppTextStyle.footnote
        .of(context)
        .copyWith(color: context.colorScheme.onSurfaceVariant);
    ref.listen(locationControllerProvider, (previous, next) {
      final issue = next.issue;
      if (issue == null || previous?.issue == issue) return;
      final detail = next.detail.isEmpty ? '' : '\n\n${next.detail}';
      unawaited(
        dialogs.showAlert(
          title: l.geoFailure,
          message: TextSpan(text: '${_failure(l, issue)}$detail'),
        ),
      );
    });
    final status = switch (phase) {
      SessionPhase.idle =>
        session.issue == null ? '' : _failure(l, session.issue!),
      SessionPhase.network => l.geoNetworkCheck,
      SessionPhase.locating => l.geoLocating,
      SessionPhase.checking => l.geoChecking,
      SessionPhase.ready => '${l.geoReady} · ${session.summary}',
      SessionPhase.active => session.summary,
      SessionPhase.closing => l.geoClosing,
    };
    return ClaudeSurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              Text(
                l.geoTitle,
                style: AppTextStyle.headline.of(context, emphasized: true),
              ),
              if (active)
                ClaudeStatusTag(label: l.running, tone: ClaudeTagTone.ok),
            ],
          ),
          ClaudeResponsiveGrid(
            desktopColumns: 2,
            breakpoint: 560,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  Text(l.geoNetwork, style: title),
                  Text(
                    '${l.actionGlobalMode} + ${l.systemProxy} + ${l.tun}',
                    style: body,
                  ),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  Text(l.geoSystem, style: title),
                  Text(l.geoInfo, style: body),
                ],
              ),
            ],
          ),
          Text(l.geoNotice, style: body),
          if (status.isNotEmpty)
            Text(
              status,
              style: title.copyWith(
                color: session.issue == null
                    ? context.colorScheme.primary
                    : context.colorScheme.error,
              ),
            ),
          Wrap(
            key: ValueKey((idle, ready, phase == SessionPhase.closing)),
            spacing: 10,
            runSpacing: 8,
            children: [
              OutlinedButton(
                onPressed: idle
                    ? () => unawaited(controller.configure())
                    : null,
                child: Text(l.geoStart),
              ),
              FilledButton(
                onPressed: idle || ready
                    ? () => unawaited(controller.launchChrome())
                    : null,
                child: Text(l.geoLaunchChrome),
              ),
              OutlinedButton(
                onPressed: idle || phase == SessionPhase.closing
                    ? null
                    : () => unawaited(controller.stop()),
                child: Text(l.geoStop),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
