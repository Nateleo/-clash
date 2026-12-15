import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:flutter/widgets.dart';

import 'claude_env_models.dart';
import 'claude_env_widgets.dart';
import 'claude_region_policy.dart';

class ClaudeProbeCardsRow extends StatelessWidget {
  const ClaudeProbeCardsRow({
    super.key,
    required this.state,
    this.webRtcBlockedByCore = false,
    required this.onRefreshAvailability,
    required this.onQueryDns,
    required this.onQueryWebRtc,
  });

  final ClaudeEnvState state;
  final bool webRtcBlockedByCore;
  final VoidCallback onRefreshAvailability;
  final VoidCallback onQueryDns;
  final VoidCallback? onQueryWebRtc;

  @override
  Widget build(BuildContext context) {
    return ClaudeResponsiveGrid(
      desktopColumns: 3,
      children: [
        _AvailabilityCard(
          availability: state.availability,
          onRefresh: onRefreshAvailability,
        ),
        _DnsLeakCard(
          dnsLeak: state.dnsLeak,
          hideIp: state.hideIp,
          onQueryDns: onQueryDns,
        ),
        _WebRtcLeakCard(
          webRtcLeak: state.webRtcLeak,
          hideIp: state.hideIp,
          blockedByCore: webRtcBlockedByCore,
          onQueryWebRtc: onQueryWebRtc,
        ),
      ],
    );
  }
}

class _AvailabilityCard extends StatelessWidget {
  const _AvailabilityCard({
    required this.availability,
    required this.onRefresh,
  });

  final ClaudeAvailabilityResult availability;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final loading = availability.isLoading;

    Widget rttCell(bool? reachable, int? ms) {
      if (loading) {
        return buildLoadingPill(context);
      }
      if (reachable == null) {
        return const ClaudeStatusTag(label: '未检测', tone: ClaudeTagTone.neutral);
      }
      if (!reachable) {
        return const ClaudeStatusTag(label: '不可达', tone: ClaudeTagTone.bad);
      }
      return Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [
          const ClaudeStatusTag(label: '正常', tone: ClaudeTagTone.ok),
          if (ms != null)
            Text(
              '${ms}ms',
              style: AppTextStyle.footnote
                  .of(context, emphasized: true)
                  .toJetBrainsMono,
            ),
        ],
      );
    }

    final (
      String statusText,
      ClaudeTagTone statusTone,
    ) = switch (availability.serviceStatusIndicator) {
      'none' => ('全部服务正常', ClaudeTagTone.ok),
      'minor' => (
        availability.serviceStatusDescription?.isNotEmpty == true
            ? availability.serviceStatusDescription!
            : '部分异常',
        ClaudeTagTone.warn,
      ),
      'major' || 'critical' => (
        availability.serviceStatusDescription?.isNotEmpty == true
            ? availability.serviceStatusDescription!
            : '服务异常',
        ClaudeTagTone.bad,
      ),
      _ => (loading ? '检测中' : '无法获取', ClaudeTagTone.neutral),
    };

    return ClaudeSurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Claude 可用性检测',
                style: AppTextStyle.subheadline.of(context, emphasized: true),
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
          const SizedBox(height: 8),
          ClaudeKvRow(
            label: 'claude.ai',
            trailing: rttCell(
              availability.claudeReachable,
              availability.claudeRttMs,
            ),
          ),
          const Divider(height: 1),
          ClaudeKvRow(
            label: 'anthropic.com',
            trailing: rttCell(
              availability.anthropicReachable,
              availability.anthropicRttMs,
            ),
          ),
          const Divider(height: 1),
          ClaudeKvRow(
            label: 'Claude 服务状态',
            trailing: loading
                ? buildLoadingPill(context)
                : ClaudeStatusTag(label: statusText, tone: statusTone),
          ),
        ],
      ),
    );
  }
}

class _DnsLeakCard extends StatelessWidget {
  const _DnsLeakCard({
    required this.dnsLeak,
    required this.hideIp,
    required this.onQueryDns,
  });

  final DnsLeakResult dnsLeak;
  final bool hideIp;
  final VoidCallback onQueryDns;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final loading = dnsLeak.state == ProbeLoadState.loading;
    final (String statusLabel, ClaudeTagTone tone) = switch (dnsLeak.state) {
      ProbeLoadState.idle => ('未检测', ClaudeTagTone.neutral),
      ProbeLoadState.loading => ('检测中', ClaudeTagTone.neutral),
      ProbeLoadState.unavailable => ('检测未完成', ClaudeTagTone.neutral),
      ProbeLoadState.ready =>
        dnsLeak.leaked
            ? ('检测到泄露', ClaudeTagTone.bad)
            : ('未检测到泄露', ClaudeTagTone.ok),
    };

    final primary = dnsLeak.servers.isNotEmpty ? dnsLeak.servers.first : null;
    final extraCount = dnsLeak.servers.length > 1
        ? dnsLeak.servers.length - 1
        : 0;

    return ClaudeSurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'DNS 泄露检测',
                style: AppTextStyle.subheadline.of(context, emphasized: true),
              ),
              OutlinedButton(
                onPressed: loading ? null : onQueryDns,
                style: ButtonStyle.from(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  minimumSize: const Size(64, 28),
                ),
                child: Text(
                  '查询DNS安全',
                  style: AppTextStyle.caption1.of(context),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClaudeKvRow(
            label: '状态',
            trailing: loading
                ? buildLoadingPill(context)
                : ClaudeStatusTag(label: statusLabel, tone: tone),
          ),
          const Divider(height: 1),
          ClaudeKvRow(
            label: 'DNS 出口',
            trailing: primary == null
                ? Text(
                    loading ? '检测中…' : '--',
                    style: AppTextStyle.footnote.of(context),
                  )
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 6,
                    children: [
                      Text(countryFlagEmoji(primary.countryCode)),
                      Flexible(
                        child: Text(
                          formatClaudeIpText(primary.ip, hideIp: hideIp),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyle.footnote
                              .of(context, emphasized: true)
                              .toJetBrainsMono,
                        ),
                      ),
                      if (extraCount > 0)
                        GestureDetector(
                          onTap: () => _showDnsServersDialog(context),
                          child: DecoratedBox(
                            decoration: ShapeDecoration(
                              color: colorScheme.surfaceContainerHighest,
                              shape: AppShape.sm,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              child: Text(
                                '+$extraCount',
                                style: AppTextStyle.caption2.of(
                                  context,
                                  emphasized: true,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
          ),
          const Divider(height: 1),
          ClaudeKvRow(
            label: '服务商',
            trailing: Text(
              primary?.isp?.isNotEmpty == true ? primary!.isp! : '--',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyle.footnote.of(context, emphasized: true),
            ),
          ),
        ],
      ),
    );
  }

  void _showDnsServersDialog(BuildContext context) {
    final lines = dnsLeak.servers
        .map(
          (s) =>
              '${countryFlagEmoji(s.countryCode)} '
              '${formatClaudeIpText(s.ip, hideIp: hideIp)}'
              '${s.countryName != null ? ' · ${s.countryName}' : ''}'
              '${s.isp != null ? ' (${s.isp})' : ''}',
        )
        .join('\n');
    unawaited(
      dialogs.showAlert(
        title: 'DNS 出口列表 (${dnsLeak.servers.length})',
        message: TextSpan(text: lines),
      ),
    );
  }
}

class _WebRtcLeakCard extends StatelessWidget {
  const _WebRtcLeakCard({
    required this.webRtcLeak,
    required this.hideIp,
    required this.blockedByCore,
    required this.onQueryWebRtc,
  });

  final WebRtcLeakResult webRtcLeak;
  final bool hideIp;
  final bool blockedByCore;
  final VoidCallback? onQueryWebRtc;

  @override
  Widget build(BuildContext context) {
    final loading = webRtcLeak.state == ProbeLoadState.loading;
    final (
      String statusLabel,
      ClaudeTagTone tone,
    ) = blockedByCore && !webRtcLeak.leaked
        ? ('内核已拦截', ClaudeTagTone.ok)
        : switch (webRtcLeak.state) {
            ProbeLoadState.idle => ('未检测', ClaudeTagTone.neutral),
            ProbeLoadState.loading => ('检测中', ClaudeTagTone.neutral),
            ProbeLoadState.unavailable => ('检测未完成', ClaudeTagTone.neutral),
            ProbeLoadState.ready =>
              webRtcLeak.ips.isEmpty
                  ? ('未检出公网地址', ClaudeTagTone.neutral)
                  : webRtcLeak.leaked
                  ? ('检测到泄露', ClaudeTagTone.bad)
                  : ('无泄露', ClaudeTagTone.ok),
          };

    final primaryIp = webRtcLeak.ips.isNotEmpty ? webRtcLeak.ips.first : null;
    final regionText = webRtcLeak.primaryCountryName != null
        ? '${countryFlagEmoji(webRtcLeak.primaryCountryCode)} '
              '${webRtcLeak.primaryCountryName}'
        : '-';

    return ClaudeSurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'WebRTC UDP 泄露检测',
                style: AppTextStyle.subheadline.of(context, emphasized: true),
              ),
              OutlinedButton(
                onPressed: (loading || blockedByCore) ? null : onQueryWebRtc,
                style: ButtonStyle.from(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  minimumSize: const Size(64, 28),
                ),
                child: Text(
                  blockedByCore ? '拦截中' : '深度查询',
                  style: AppTextStyle.caption1.of(context),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClaudeKvRow(
            label: '状态',
            trailing: loading
                ? buildLoadingPill(context)
                : ClaudeStatusTag(label: statusLabel, tone: tone),
          ),
          const Divider(height: 1),
          ClaudeKvRow(
            label: 'UDP 出口',
            trailing: Text(
              primaryIp != null
                  ? formatClaudeIpText(primaryIp, hideIp: hideIp)
                  : (loading ? '检测中…' : '-'),
              style: AppTextStyle.footnote
                  .of(context, emphasized: true)
                  .toJetBrainsMono,
            ),
          ),
          const Divider(height: 1),
          ClaudeKvRow(
            label: '归属地',
            trailing: Text(
              regionText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyle.footnote.of(context, emphasized: true),
            ),
          ),
        ],
      ),
    );
  }
}
