import 'dart:math' as math;

import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:flutter/widgets.dart';

import 'claude_env_models.dart';
import 'claude_env_widgets.dart';
import 'claude_region_policy.dart';

class ClaudeRiskCard extends StatelessWidget {
  const ClaudeRiskCard({
    super.key,
    required this.state,
    required this.isExporting,
    required this.onToggleHideIp,
    required this.onToggleLocalEnv,
    required this.onRescan,
    required this.onExportImage,
  });

  final ClaudeEnvState state;
  final bool isExporting;
  final ValueChanged<bool> onToggleHideIp;
  final ValueChanged<bool> onToggleLocalEnv;
  final VoidCallback onRescan;
  final VoidCallback onExportImage;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final assessment = state.assessment;
    final primary = state.primaryExitInfo;
    final supported = isClaudeRegionSupported(primary?.countryCode);
    final regionName = primary == null
        ? ''
        : '（${countryDisplayName(primary.countryCode, fallback: primary.countryName)}）';

    final (supportLabel, supportTone) = switch (supported) {
      true => ('正常', ClaudeTagTone.ok),
      false => ('不支持', ClaudeTagTone.bad),
      null => ('未知', ClaudeTagTone.neutral),
    };

    return ClaudeSurfaceCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 16,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 12,
                children: [
                  Text(
                    'Claude AI 风险评分 (Risk Score)',
                    style: AppTextStyle.headline.of(context, emphasized: true),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 6,
                    children: [
                      Text(
                        '隐藏IP',
                        style: AppTextStyle.footnote
                            .of(context)
                            .copyWith(color: colorScheme.onSurfaceVariant),
                      ),
                      Switch(
                        value: state.hideIp,
                        onChanged: onToggleHideIp,
                        semanticLabel: '隐藏IP',
                      ),
                    ],
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                children: [
                  Text(
                    'Claude 支持地区$regionName',
                    style: AppTextStyle.footnote
                        .of(context)
                        .copyWith(color: colorScheme.onSurfaceVariant),
                  ),
                  ClaudeStatusTag(label: supportLabel, tone: supportTone),
                ],
              ),
            ],
          ),
          LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 660;
              final gauge = _RiskDonutGauge(
                assessment: assessment,
                isScanning: state.isScanning,
              );
              final details = _RiskDetailsColumn(
                state: state,
                isExporting: isExporting,
                onToggleLocalEnv: onToggleLocalEnv,
                onRescan: onRescan,
                onExportImage: onExportImage,
              );
              if (wide) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  spacing: 24,
                  children: [
                    gauge,
                    Expanded(child: details),
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.center,
                spacing: 18,
                children: [gauge, details],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _RiskDonutGauge extends StatelessWidget {
  const _RiskDonutGauge({required this.assessment, required this.isScanning});

  final ClaudeRiskAssessment assessment;
  final bool isScanning;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final determined = assessment.determined;
    final ringColor = determined
        ? gradeColorOf(assessment.grade)
        : colorScheme.outline;
    final badgeBg = determined
        ? ringColor.withValues(alpha: 0.14)
        : colorScheme.surfaceContainerHighest;
    final scoreText = determined ? '${assessment.score}' : '--';
    final badgeText = isScanning && !determined
        ? '检测中'
        : determined
        ? (assessment.regionRestricted ? '地区受限' : assessment.grade.label)
        : '待检测';
    final statusGlyph = determined
        ? (assessment.regionRestricted || assessment.score >= 46
              ? AppGlyphs.warning
              : AppGlyphs.checkCircle)
        : AppGlyphs.clock;

    return SizedBox.square(
      dimension: 176,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CustomPaint(
            size: const Size.square(176),
            painter: _DonutRingPainter(
              progress: determined ? assessment.score / 100.0 : 0,
              trackColor: colorScheme.surfaceContainerHighest,
              arcColor: ringColor,
            ),
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              GlyphIcon(statusGlyph, size: 22, color: ringColor),
              const SizedBox(height: 2),
              Text(
                scoreText,
                style: AppTextStyle.display
                    .of(context, emphasized: true)
                    .copyWith(color: ringColor),
              ),
              Text(
                '/ 100',
                style: AppTextStyle.caption1
                    .of(context)
                    .copyWith(color: colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 6),
              DecoratedBox(
                decoration: ShapeDecoration(
                  color: badgeBg,
                  shape: AppShape.full,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 3,
                  ),
                  child: Text(
                    badgeText,
                    style: AppTextStyle.caption1
                        .of(context, emphasized: true)
                        .copyWith(color: ringColor),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DonutRingPainter extends CustomPainter {
  const _DonutRingPainter({
    required this.progress,
    required this.trackColor,
    required this.arcColor,
  });

  final double progress;
  final Color trackColor;
  final Color arcColor;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 11.0;
    final rect = (Offset.zero & size).deflate(stroke / 2);
    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    canvas.drawArc(rect, 0, math.pi * 2, false, trackPaint);

    if (progress <= 0) {
      return;
    }
    final sweep = math.max(0.05, progress.clamp(0.0, 1.0)) * math.pi * 2;
    final arcPaint = Paint()
      ..color = arcColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, -math.pi / 2, sweep, false, arcPaint);
  }

  @override
  bool shouldRepaint(_DonutRingPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.trackColor != trackColor ||
      oldDelegate.arcColor != arcColor;
}

class _RiskDetailsColumn extends StatelessWidget {
  const _RiskDetailsColumn({
    required this.state,
    required this.isExporting,
    required this.onToggleLocalEnv,
    required this.onRescan,
    required this.onExportImage,
  });

  final ClaudeEnvState state;
  final bool isExporting;
  final ValueChanged<bool> onToggleLocalEnv;
  final VoidCallback onRescan;
  final VoidCallback onExportImage;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final assessment = state.assessment;
    final summaryColor = !assessment.determined
        ? colorScheme.onSurface
        : assessment.canUseClaude
        ? colorScheme.success
        : assessment.regionRestricted || assessment.score >= 46
        ? colorScheme.error
        : colorScheme.warning;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      spacing: 12,
      children: [
        Text(
          state.isScanning && !assessment.determined
              ? '正在评估当前网络与机器环境风险…'
              : assessment.summary,
          textAlign: TextAlign.center,
          style: AppTextStyle.callout
              .of(context, emphasized: true)
              .copyWith(color: summaryColor),
        ),
        _RiskSpectrumBar(
          score: assessment.determined ? assessment.score : 0,
          determined: assessment.determined,
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          spacing: 8,
          children: [
            Text(
              '风险构成（分值越低越安全，< 10 分可直接使用 Claude）',
              style: AppTextStyle.caption1
                  .of(context)
                  .copyWith(color: colorScheme.onSurfaceVariant),
            ),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final factor in assessment.factors)
                  _RiskFactorChip(factor: factor),
              ],
            ),
          ],
        ),
        const SizedBox(height: 2),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 10,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: state.isScanning ? null : onRescan,
              icon: state.isScanning
                  ? ActivityIndicator(size: 16, color: colorScheme.onPrimary)
                  : const GlyphIcon(AppGlyphs.refresh, fill: 1, size: 18),
              label: Text(state.isScanning ? '检测中…' : '重新检测'),
            ),
            OutlinedButton.icon(
              onPressed: (!assessment.determined || isExporting)
                  ? null
                  : onExportImage,
              icon: isExporting
                  ? const ActivityIndicator(size: 16)
                  : const GlyphIcon(AppGlyphs.export, size: 18),
              label: Text(isExporting ? '正在生成…' : '保存结果图片'),
            ),
          ],
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Checkbox(
              value: state.includeLocalEnvironment,
              onChanged: (val) => onToggleLocalEnv(val ?? true),
            ),
            Flexible(
              child: GestureDetector(
                onTap: () => onToggleLocalEnv(!state.includeLocalEnvironment),
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '本地环境因素 ',
                        style: AppTextStyle.footnote.of(
                          context,
                          emphasized: true,
                        ),
                      ),
                      TextSpan(
                        text: '计入 WebRTC、DNS、时区、字体等检测结果',
                        style: AppTextStyle.caption1
                            .of(context)
                            .copyWith(color: colorScheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _RiskSpectrumBar extends StatelessWidget {
  const _RiskSpectrumBar({required this.score, required this.determined});

  final int score;
  final bool determined;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final captionStyle = AppTextStyle.caption2
        .of(context)
        .copyWith(color: colorScheme.onSurfaceVariant);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 4,
      children: [
        SizedBox(
          height: 18,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final ratio = (score.clamp(0, 100)) / 100.0;
              final markerX = (width * ratio).clamp(
                2.0,
                math.max(2.0, width - 2.0),
              );
              return Stack(
                alignment: Alignment.centerLeft,
                children: [
                  ClipRSuperellipse(
                    borderRadius: AppRadius.full,
                    child: Container(
                      height: 8,
                      decoration: const ShapeDecoration(
                        shape: AppShape.full,
                        gradient: LinearGradient(
                          colors: [
                            Color(0xFF1A7F37),
                            Color(0xFF94D82D),
                            Color(0xFFFFD43B),
                            Color(0xFFFF922B),
                            Color(0xFFCF222E),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (determined)
                    Positioned(
                      left: markerX - 2,
                      child: DecoratedBox(
                        decoration: ShapeDecoration(
                          color: colorScheme.onSurface,
                          shape: AppShape.xs,
                        ),
                        child: const SizedBox(width: 4, height: 16),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('0 极低风险', style: captionStyle),
            Text('25', style: captionStyle),
            Text('50', style: captionStyle),
            Text('75', style: captionStyle),
            Text('100 极度危险', style: captionStyle),
          ],
        ),
      ],
    );
  }
}

class _RiskFactorChip extends StatelessWidget {
  const _RiskFactorChip({required this.factor});

  final ClaudeRiskFactor factor;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final (Color bg, Color fg) = switch (factor.kind) {
      ClaudeRiskFactorKind.clear => (
        colorScheme.successContainer,
        colorScheme.onSuccessContainer,
      ),
      ClaudeRiskFactorKind.notice => (
        colorScheme.surfaceContainerHighest,
        colorScheme.onSurfaceVariant,
      ),
      ClaudeRiskFactorKind.weak => (
        colorScheme.warningContainer,
        colorScheme.onWarningContainer,
      ),
      ClaudeRiskFactorKind.network ||
      ClaudeRiskFactorKind.abuse ||
      ClaudeRiskFactorKind.strong ||
      ClaudeRiskFactorKind.restricted => (
        colorScheme.errorContainer,
        colorScheme.onErrorContainer,
      ),
    };

    final showTag =
        factor.kind != ClaudeRiskFactorKind.clear &&
        factor.kind != ClaudeRiskFactorKind.notice;
    final suffix = showTag
        ? '（${factor.kind.tagLabel}${factor.points > 0 ? ' +${factor.points}' : ''}）'
        : '';

    return DecoratedBox(
      decoration: ShapeDecoration(color: bg, shape: AppShape.md),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Text(
          '${factor.message}$suffix',
          style: AppTextStyle.caption1
              .of(context, emphasized: true)
              .copyWith(color: fg),
        ),
      ),
    );
  }
}
