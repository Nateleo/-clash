import 'package:fl_clash/ui/ui.dart';
import 'package:flutter/widgets.dart';

import 'claude_env_models.dart';
import 'claude_network_probes.dart';

enum ClaudeTagTone { ok, warn, bad, neutral }

class ClaudeSurfaceCard extends StatelessWidget {
  const ClaudeSurfaceCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return Container(
      decoration: ShapeDecoration(
        color: SurfaceLevel.card.colorOf(colorScheme),
        shape: AppShape.all(AppCorner.xl).copyWith(
          side: BorderSide(
            color: colorScheme.outlineVariant.withValues(alpha: 0.45),
            width: 0.75,
          ),
        ),
      ),
      padding: padding,
      child: child,
    );
  }
}

class ClaudeStatusTag extends StatelessWidget {
  const ClaudeStatusTag({super.key, required this.label, required this.tone});

  final String label;
  final ClaudeTagTone tone;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final (Color bg, Color fg) = switch (tone) {
      ClaudeTagTone.ok => (
        colorScheme.successContainer,
        colorScheme.onSuccessContainer,
      ),
      ClaudeTagTone.warn => (
        colorScheme.warningContainer,
        colorScheme.onWarningContainer,
      ),
      ClaudeTagTone.bad => (
        colorScheme.errorContainer,
        colorScheme.onErrorContainer,
      ),
      ClaudeTagTone.neutral => (
        colorScheme.surfaceContainerHighest,
        colorScheme.onSurfaceVariant,
      ),
    };
    return DecoratedBox(
      decoration: ShapeDecoration(color: bg, shape: AppShape.sm),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTextStyle.caption1
              .of(context, emphasized: true)
              .copyWith(color: fg),
        ),
      ),
    );
  }
}

class ClaudeKvRow extends StatelessWidget {
  const ClaudeKvRow({super.key, required this.label, required this.trailing});

  final String label;
  final Widget trailing;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            flex: 4,
            child: Text(
              label,
              style: AppTextStyle.footnote
                  .of(context)
                  .copyWith(color: colorScheme.onSurfaceVariant),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 6,
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: trailing,
            ),
          ),
        ],
      ),
    );
  }
}

class ClaudeResponsiveGrid extends StatelessWidget {
  const ClaudeResponsiveGrid({
    super.key,
    required this.children,
    this.desktopColumns = 3,
    this.breakpoint = 780,
    this.gap = 12,
  });

  final List<Widget> children;
  final int desktopColumns;
  final double breakpoint;
  final double gap;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= breakpoint;
        if (!wide) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: gap,
            children: children,
          );
        }
        final rows = <Widget>[];
        for (var i = 0; i < children.length; i += desktopColumns) {
          final slice = children.skip(i).take(desktopColumns).toList();
          rows.add(
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: gap,
                children: [
                  for (final item in slice) Expanded(child: item),
                  for (var pad = slice.length; pad < desktopColumns; pad++)
                    const Expanded(child: SizedBox.shrink()),
                ],
              ),
            ),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: gap,
          children: rows,
        );
      },
    );
  }
}

String formatClaudeIpText(String? ip, {required bool hideIp}) {
  if (ip == null || ip.isEmpty) {
    return '--';
  }
  return hideIp ? maskClaudeIp(ip) : ip;
}

ClaudeTagTone boolRiskTagTone(bool? flag, {bool trueIsWarnOnly = false}) {
  if (flag == null) {
    return ClaudeTagTone.neutral;
  }
  if (!flag) {
    return ClaudeTagTone.ok;
  }
  return trueIsWarnOnly ? ClaudeTagTone.warn : ClaudeTagTone.bad;
}

Widget buildLoadingPill(BuildContext context, {String label = '检测中'}) {
  final colorScheme = context.colorScheme;
  return Row(
    mainAxisSize: MainAxisSize.min,
    spacing: 6,
    children: [
      const ActivityIndicator(size: 14),
      Text(
        label,
        style: AppTextStyle.caption1
            .of(context)
            .copyWith(color: colorScheme.onSurfaceVariant),
      ),
    ],
  );
}

Color gradeColorOf(ClaudeRiskGrade grade) => Color(grade.colorValue);
