import 'package:fl_clash/ui/ui.dart';
import 'package:flutter/widgets.dart';

import 'claude_env_models.dart';
import 'claude_env_widgets.dart';

class ClaudeDeviceCard extends StatelessWidget {
  const ClaudeDeviceCard({
    super.key,
    required this.localEnv,
    required this.isScanning,
  });

  final LocalEnvironmentInfo localEnv;
  final bool isScanning;

  @override
  Widget build(BuildContext context) {
    final loading = !localEnv.collected && isScanning;
    final valueStyle = AppTextStyle.footnote.of(context, emphasized: true);

    final (
      String tzTag,
      ClaudeTagTone tzTone,
    ) = switch (localEnv.timezoneConsistent) {
      true => ('时区一致', ClaudeTagTone.ok),
      false => ('时区不一致', ClaudeTagTone.bad),
      null => ('无法判断', ClaudeTagTone.neutral),
    };

    final (
      String langTag,
      ClaudeTagTone langTone,
    ) = switch (localEnv.languageConsistent) {
      true => ('语言一致', ClaudeTagTone.ok),
      false => ('语言不一致', ClaudeTagTone.warn),
      null => ('无法判断', ClaudeTagTone.neutral),
    };

    return ClaudeSurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Claude AI 出口IP用户设备信息',
            style: AppTextStyle.subheadline.of(context, emphasized: true),
          ),
          const SizedBox(height: 10),
          ClaudeKvRow(
            label: '时区',
            trailing: loading
                ? buildLoadingPill(context)
                : Wrap(
                    alignment: WrapAlignment.end,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      ClaudeStatusTag(label: tzTag, tone: tzTone),
                      Text(
                        localEnv.collected ? localEnv.timezoneDisplay : '--',
                        style: valueStyle,
                      ),
                    ],
                  ),
          ),
          const Divider(height: 1),
          ClaudeKvRow(
            label: '语言',
            trailing: loading
                ? buildLoadingPill(context)
                : Wrap(
                    alignment: WrapAlignment.end,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      ClaudeStatusTag(label: langTag, tone: langTone),
                      Text(
                        localEnv.locales.isNotEmpty
                            ? localEnv.locales.join(', ')
                            : '--',
                        style: valueStyle,
                      ),
                    ],
                  ),
          ),
          const Divider(height: 1),
          ClaudeKvRow(
            label: '操作系统 / 客户端引擎',
            trailing: Text(
              localEnv.collected ? localEnv.osPlatformSummary : '--',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: valueStyle,
            ),
          ),
          const Divider(height: 1),
          ClaudeKvRow(
            label: 'Cookie',
            trailing: ClaudeStatusTag(
              label: localEnv.cookieEnabled ? '已启用' : '已禁用',
              tone: localEnv.cookieEnabled
                  ? ClaudeTagTone.ok
                  : ClaudeTagTone.bad,
            ),
          ),
          const Divider(height: 1),
          ClaudeKvRow(
            label: 'WebGL / 图形渲染器',
            trailing: Text(
              localEnv.collected ? localEnv.gpuRenderer : '--',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.end,
              style: valueStyle,
            ),
          ),
          const Divider(height: 1),
          ClaudeKvRow(
            label: 'Canvas 指纹',
            trailing: Text(
              localEnv.collected ? localEnv.canvasFingerprint : '--',
              style: valueStyle.toJetBrainsMono,
            ),
          ),
          const Divider(height: 1),
          ClaudeKvRow(
            label: 'WebGL / 图形指纹',
            trailing: Text(
              localEnv.collected ? localEnv.webglFingerprint : '--',
              style: valueStyle.toJetBrainsMono,
            ),
          ),
        ],
      ),
    );
  }
}
