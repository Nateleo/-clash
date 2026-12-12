import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:flutter/widgets.dart';

import 'claude_env_models.dart';
import 'claude_env_widgets.dart';
import 'claude_region_policy.dart';

class ClaudeExitIpRow extends StatelessWidget {
  const ClaudeExitIpRow({super.key, required this.state});

  final ClaudeEnvState state;

  @override
  Widget build(BuildContext context) {
    return ClaudeResponsiveGrid(
      children: [
        _ExitSlotCard(
          title: '当前看到的 IPv4 地址',
          slot: state.siteExit,
          hideIp: state.hideIp,
          glyph: AppGlyphs.locate,
        ),
        _ExitSlotCard(
          title: 'CloudFlare 出口 IP',
          slot: state.cloudflareExit,
          hideIp: state.hideIp,
          glyph: AppGlyphs.cloudSync,
        ),
        _ExitSlotCard(
          title: 'Claude AI 出口 IP',
          slot: state.claudeExit,
          hideIp: state.hideIp,
          glyph: AppGlyphs.verified,
        ),
      ],
    );
  }
}

class _ExitSlotCard extends StatelessWidget {
  const _ExitSlotCard({
    required this.title,
    required this.slot,
    required this.hideIp,
    required this.glyph,
  });

  final String title;
  final ExitEndpointSlot slot;
  final bool hideIp;
  final Glyph glyph;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final info = slot.info;
    final flag = countryFlagEmoji(info?.countryCode);
    final ipText = switch (slot.state) {
      ProbeLoadState.loading => '检测中…',
      ProbeLoadState.unavailable => '暂未获取',
      ProbeLoadState.idle => '--',
      ProbeLoadState.ready => formatClaudeIpText(info?.ip, hideIp: hideIp),
    };
    final location = switch (slot.state) {
      ProbeLoadState.loading => '正在查询出口节点',
      ProbeLoadState.unavailable => '无法连接检测节点',
      ProbeLoadState.idle => '--',
      ProbeLoadState.ready => info?.locationText ?? '未知归属地',
    };

    return ClaudeSurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Row(
            spacing: 6,
            children: [
              GlyphIcon(glyph, size: 16, color: colorScheme.primary),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyle.footnote
                      .of(context)
                      .copyWith(color: colorScheme.onSurfaceVariant),
                ),
              ),
              if (slot.state == ProbeLoadState.loading)
                const ActivityIndicator(size: 14),
            ],
          ),
          GestureDetector(
            onTap: info?.ip != null
                ? () => unawaited(dialogs.copy(info!.ip))
                : null,
            child: Row(
              spacing: 8,
              children: [
                Text(flag, style: AppTextStyle.title3.of(context)),
                Expanded(
                  child: Text(
                    ipText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyle.title3
                        .of(context, emphasized: true)
                        .toJetBrainsMono,
                  ),
                ),
              ],
            ),
          ),
          Text(
            location,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyle.footnote
                .of(context)
                .copyWith(color: colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class ClaudeDetailMatrixRow extends StatelessWidget {
  const ClaudeDetailMatrixRow({super.key, required this.state});

  final ClaudeEnvState state;

  @override
  Widget build(BuildContext context) {
    final primary = state.primaryExitInfo;
    return ClaudeResponsiveGrid(
      children: [
        _ExitAttrCard(info: primary, isScanning: state.isScanning),
        _ExitSecurityCard(info: primary, isScanning: state.isScanning),
        _LocalEnvCard(localEnv: state.localEnv, isScanning: state.isScanning),
      ],
    );
  }
}

class _ExitAttrCard extends StatelessWidget {
  const _ExitAttrCard({required this.info, required this.isScanning});

  final ExitIpInfo? info;
  final bool isScanning;

  @override
  Widget build(BuildContext context) {
    final valueStyle = AppTextStyle.footnote.of(context, emphasized: true);
    final loading = info == null && isScanning;
    final isDc = info?.isDatacenter;
    final (String typeLabel, ClaudeTagTone typeTone) = switch (isDc) {
      true => ('机房 IP (Hosting)', ClaudeTagTone.warn),
      false => ('非机房 IP', ClaudeTagTone.ok),
      null => ('类型未知', ClaudeTagTone.neutral),
    };

    return ClaudeSurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Claude AI 出口IP 属性',
            style: AppTextStyle.subheadline.of(context, emphasized: true),
          ),
          const SizedBox(height: 10),
          ClaudeKvRow(
            label: '地区',
            trailing: loading
                ? buildLoadingPill(context)
                : Text(
                    info != null
                        ? countryDisplayName(
                            info!.countryCode,
                            fallback: info!.countryName,
                          )
                        : '--',
                    style: valueStyle,
                  ),
          ),
          const Divider(height: 1),
          ClaudeKvRow(
            label: '城市',
            trailing: Text(
              info?.city?.isNotEmpty == true ? info!.city! : '--',
              style: valueStyle,
            ),
          ),
          const Divider(height: 1),
          ClaudeKvRow(
            label: 'IP 属性',
            trailing: loading
                ? buildLoadingPill(context)
                : ClaudeStatusTag(label: typeLabel, tone: typeTone),
          ),
          const Divider(height: 1),
          ClaudeKvRow(
            label: 'ASN',
            trailing: Text(
              info?.asn?.isNotEmpty == true ? info!.asn! : '--',
              style: valueStyle.toJetBrainsMono,
            ),
          ),
          const Divider(height: 1),
          ClaudeKvRow(
            label: '运营商',
            trailing: Text(
              info?.organization?.isNotEmpty == true
                  ? info!.organization!
                  : (info?.isp ?? '--'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: valueStyle,
            ),
          ),
        ],
      ),
    );
  }
}

class _ExitSecurityCard extends StatelessWidget {
  const _ExitSecurityCard({required this.info, required this.isScanning});

  final ExitIpInfo? info;
  final bool isScanning;

  @override
  Widget build(BuildContext context) {
    final loading = info == null && isScanning;

    Widget flagTag(bool? flag, {bool crawler = false, bool warnOnly = false}) {
      if (loading) {
        return buildLoadingPill(context);
      }
      final label = switch (flag) {
        true => crawler ? '是' : '检测到',
        false => crawler ? '否' : '未检测到',
        null => '未知',
      };
      return ClaudeStatusTag(
        label: label,
        tone: boolRiskTagTone(flag, trueIsWarnOnly: warnOnly),
      );
    }

    return ClaudeSurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Claude AI 出口IP安全检测',
            style: AppTextStyle.subheadline.of(context, emphasized: true),
          ),
          const SizedBox(height: 10),
          ClaudeKvRow(label: 'VPN', trailing: flagTag(info?.isVpn)),
          const Divider(height: 1),
          ClaudeKvRow(label: '代理 (Proxy)', trailing: flagTag(info?.isProxy)),
          const Divider(height: 1),
          ClaudeKvRow(label: 'Tor', trailing: flagTag(info?.isTor)),
          const Divider(height: 1),
          ClaudeKvRow(
            label: '机器人 (Crawler)',
            trailing: flagTag(info?.isCrawler, crawler: true, warnOnly: true),
          ),
          const Divider(height: 1),
          ClaudeKvRow(
            label: '滥用记录',
            trailing: flagTag(info?.isAbuser, warnOnly: true),
          ),
        ],
      ),
    );
  }
}

class _LocalEnvCard extends StatelessWidget {
  const _LocalEnvCard({required this.localEnv, required this.isScanning});

  final LocalEnvironmentInfo localEnv;
  final bool isScanning;

  @override
  Widget build(BuildContext context) {
    final loading = !localEnv.collected && isScanning;
    final fontInference = localEnv.fontInference;

    final (String fontLabel, ClaudeTagTone fontTone) = !localEnv.collected
        ? (loading ? '检测中' : '未知', ClaudeTagTone.neutral)
        : !fontInference.available
        ? ('无法判断', ClaudeTagTone.neutral)
        : fontInference.restrictedHint
        ? ('存在地区限制线索', ClaudeTagTone.warn)
        : (
            fontInference.topRegionName != null
                ? '关联 ${fontInference.topRegionName}'
                : '未见受限线索',
            ClaudeTagTone.ok,
          );

    return ClaudeSurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '本地环境检测',
            style: AppTextStyle.subheadline.of(context, emphasized: true),
          ),
          const SizedBox(height: 10),
          ClaudeKvRow(
            label: '中国产浏览器 / 应用内 WebView',
            trailing: loading
                ? buildLoadingPill(context)
                : ClaudeStatusTag(
                    label: localEnv.cnBrowserOrWebView ? '检测到' : '未检测到',
                    tone: localEnv.cnBrowserOrWebView
                        ? ClaudeTagTone.bad
                        : ClaudeTagTone.ok,
                  ),
          ),
          const Divider(height: 1),
          ClaudeKvRow(
            label: '中国产设备品牌',
            trailing: loading
                ? buildLoadingPill(context)
                : ClaudeStatusTag(
                    label: localEnv.cnDeviceBrand ? '检测到' : '未检测到',
                    tone: localEnv.cnDeviceBrand
                        ? ClaudeTagTone.bad
                        : ClaudeTagTone.ok,
                  ),
          ),
          const Divider(height: 1),
          ClaudeKvRow(
            label: '字体地区推断',
            trailing: loading
                ? buildLoadingPill(context)
                : ClaudeStatusTag(label: fontLabel, tone: fontTone),
          ),
          const Divider(height: 1),
          ClaudeKvRow(
            label: '简体中文语言环境',
            trailing: loading
                ? buildLoadingPill(context)
                : ClaudeStatusTag(
                    label: localEnv.simplifiedChineseLocale ? '检测到' : '未检测到',
                    tone: localEnv.simplifiedChineseLocale
                        ? ClaudeTagTone.warn
                        : ClaudeTagTone.ok,
                  ),
          ),
          const Divider(height: 1),
          ClaudeKvRow(
            label: 'Emoji 渲染风格',
            trailing: loading
                ? buildLoadingPill(context)
                : ClaudeStatusTag(
                    label: localEnv.emojiFlagRendered ? '正常' : '缺失国旗渲染',
                    tone: localEnv.emojiFlagRendered
                        ? ClaudeTagTone.ok
                        : ClaudeTagTone.warn,
                  ),
          ),
        ],
      ),
    );
  }
}
