import 'package:fl_clash/ui/ui.dart';
import 'package:flutter/widgets.dart';

import 'claude_env_models.dart';
import 'claude_env_widgets.dart';

class ClaudeStatusBoardCard extends StatelessWidget {
  const ClaudeStatusBoardCard({
    super.key,
    required this.board,
    required this.onRefresh,
  });

  final ClaudeStatusBoardResult board;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final loading = board.isLoading;

    return ClaudeSurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'Claude AI 各系统当前的运行状态',
                  style: AppTextStyle.subheadline.of(context, emphasized: true),
                ),
              ),
              OutlinedButton(
                onPressed: loading ? null : onRefresh,
                style: ButtonStyle.from(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  minimumSize: const Size(48, 28),
                ),
                child: Text('刷新', style: AppTextStyle.caption1.of(context)),
              ),
            ],
          ),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: Text(
              'Uptime over the past 90 days',
              style: AppTextStyle.caption2
                  .of(context)
                  .copyWith(color: colorScheme.onSurfaceVariant),
            ),
          ),
          if (loading && board.components.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Center(
                child: buildLoadingPill(context, label: '正在获取官方服务状态…'),
              ),
            )
          else if (board.components.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Center(
                child: Text(
                  board.error ?? '暂时无法获取 Claude 运行状态',
                  style: AppTextStyle.footnote
                      .of(context)
                      .copyWith(color: colorScheme.onSurfaceVariant),
                ),
              ),
            )
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 16,
              children: [
                for (var i = 0; i < board.components.length; i++) ...[
                  if (i > 0) const Divider(height: 1),
                  _StatusComponentRow(component: board.components[i]),
                ],
              ],
            ),
        ],
      ),
    );
  }
}

class _StatusComponentRow extends StatelessWidget {
  const _StatusComponentRow({required this.component});

  final ClaudeStatusComponent component;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final statusColor = switch (component.status) {
      'operational' => colorScheme.success,
      'major_outage' => colorScheme.error,
      'degraded_performance' ||
      'partial_outage' ||
      'under_maintenance' => colorScheme.warning,
      _ => colorScheme.onSurfaceVariant,
    };

    final barColors = _resolveDayColors(component, colorScheme);
    final captionStyle = AppTextStyle.caption2
        .of(context)
        .copyWith(color: colorScheme.onSurfaceVariant);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          spacing: 12,
          children: [
            Expanded(
              child: Text(
                component.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyle.footnote.of(context, emphasized: true),
              ),
            ),
            Text(
              component.statusLabel,
              style: AppTextStyle.caption1
                  .of(context, emphasized: true)
                  .copyWith(color: statusColor),
            ),
          ],
        ),
        SizedBox(
          height: 22,
          child: CustomPaint(painter: _UptimeBarsPainter(colors: barColors)),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('90 days ago', style: captionStyle),
            Text(
              component.uptime != null && component.uptime!.isNotEmpty
                  ? '${component.uptime} % uptime'
                  : '实时状态已同步',
              style: captionStyle,
            ),
            Text('Today', style: captionStyle),
          ],
        ),
      ],
    );
  }

  List<Color> _resolveDayColors(
    ClaudeStatusComponent component,
    ColorScheme colorScheme,
  ) {
    if (component.days.isNotEmpty) {
      return [
        for (final raw in component.days)
          _parseHexColor(raw) ?? colorScheme.surfaceContainerHighest,
      ];
    }
    final liveColor = switch (component.status) {
      'operational' => colorScheme.success,
      'major_outage' => colorScheme.error,
      'degraded_performance' ||
      'partial_outage' ||
      'under_maintenance' => colorScheme.warning,
      _ => colorScheme.surfaceContainerHighest,
    };
    return [
      for (var i = 0; i < 89; i++) colorScheme.surfaceContainerHighest,
      liveColor,
    ];
  }

  Color? _parseHexColor(String value) {
    final cleaned = value.trim().replaceFirst('#', '');
    if (cleaned.length == 6) {
      final parsed = int.tryParse('FF$cleaned', radix: 16);
      return parsed != null ? Color(parsed) : null;
    }
    if (cleaned.length == 8) {
      final parsed = int.tryParse(cleaned, radix: 16);
      return parsed != null ? Color(parsed) : null;
    }
    return null;
  }
}

class _UptimeBarsPainter extends CustomPainter {
  const _UptimeBarsPainter({required this.colors});

  final List<Color> colors;

  @override
  void paint(Canvas canvas, Size size) {
    if (colors.isEmpty || size.width <= 0 || size.height <= 0) {
      return;
    }
    final count = colors.length;
    const gap = 2.0;
    final totalGap = gap * (count - 1);
    final barWidth = ((size.width - totalGap) / count).clamp(1.5, 16.0);
    final paint = Paint()..style = PaintingStyle.fill;
    final radius = Radius.circular(barWidth >= 4 ? 2.0 : 1.0);

    for (var i = 0; i < count; i++) {
      final left = i * (barWidth + gap);
      if (left >= size.width) {
        break;
      }
      final rect = Rect.fromLTWH(left, 0, barWidth, size.height);
      paint.color = colors[i];
      canvas.drawRSuperellipse(
        RSuperellipse.fromRectAndRadius(rect, radius),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_UptimeBarsPainter oldDelegate) =>
      oldDelegate.colors != colors;
}
