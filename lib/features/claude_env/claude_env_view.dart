import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/providers/ai_network_override.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'claude_device_card.dart';
import 'claude_env_models.dart';
import 'claude_env_provider.dart';
import 'claude_exit_cards.dart';
import 'claude_export_image.dart';
import 'claude_probe_cards.dart';
import 'claude_risk_card.dart';
import 'claude_status_board_card.dart';
import 'desktop/location_card.dart';

class ClaudeEnvView extends ConsumerStatefulWidget {
  const ClaudeEnvView({super.key});

  @override
  ConsumerState<ClaudeEnvView> createState() => _ClaudeEnvViewState();
}

class _ClaudeEnvViewState extends ConsumerState<ClaudeEnvView> {
  late final ScrollController _controller;
  final _reportKey = GlobalKey();
  var _exporting = false;

  @override
  void initState() {
    super.initState();
    _controller = sheetScrollController(context);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      final current = ref.read(claudeEnvProvider);
      if (!current.hasScanned && !current.isScanning) {
        unawaited(ref.read(claudeEnvProvider.notifier).runFullScan());
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _handleExportImage() async {
    if (_exporting) {
      return;
    }
    setState(() => _exporting = true);
    try {
      await exportClaudeEnvReportImage(_reportKey);
    } finally {
      if (mounted) {
        setState(() => _exporting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<ClaudeEnvState>(claudeEnvProvider, (prev, next) {
      if (!next.isScanning &&
          next.hasScanned &&
          next.assessment.canUseClaude &&
          next.lastPopupScanEpoch != next.scanEpoch) {
        ref.read(claudeEnvProvider.notifier).markPopupShown(next.scanEpoch);
        unawaited(
          dialogs.showAlert(
            title: '环境检测通过 · 可以使用 Claude',
            message: TextSpan(
              text:
                  '当前 Claude 环境风险分为 ${next.assessment.score} 分'
                  '（低于 10 分阈值），出口地区受支持且环境纯净，可以放心使用 Claude。',
            ),
          ),
        );
      }
    });

    final state = ref.watch(claudeEnvProvider);
    final configured = ref.watch(aiNetworkOverrideProvider) != null;
    final notifier = ref.read(claudeEnvProvider.notifier);

    return Scaffold(
      title: context.appLocalizations.claudeEnv,
      actions: [
        AppBarActionButton(
          data: IconButtonData(
            glyph: AppGlyphs.refresh,
            tooltip: '重新检测',
            isLoading: state.isScanning,
            onPressed: () => unawaited(notifier.runFullScan()),
          ),
        ),
      ],
      body: Builder(
        builder: (context) => SingleChildScrollView(
          controller: _controller,
          padding: context.listInsets.page(
            top: context.sectionsTopPadding,
            bottom: 24 + context.bottomInset,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              if (system.isMacOS || system.isWindows) const LocationCard(),
              RepaintBoundary(
                key: _reportKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 12,
                  children: [
                    ClaudeRiskCard(
                      state: state,
                      isExporting: _exporting,
                      onToggleHideIp: notifier.setHideIp,
                      onToggleLocalEnv: notifier.setIncludeLocalEnvironment,
                      onRescan: () => unawaited(notifier.runFullScan()),
                      onExportImage: () => unawaited(_handleExportImage()),
                    ),
                    ClaudeExitIpRow(state: state),
                    ClaudeDetailMatrixRow(state: state),
                    ClaudeProbeCardsRow(
                      state: state,
                      webRtcBlockedByCore: configured,
                      onRefreshAvailability: () =>
                          unawaited(notifier.refreshAvailability()),
                      onQueryDns: () => unawaited(notifier.runDnsCheck()),
                      onQueryWebRtc: configured
                          ? null
                          : () => unawaited(notifier.runWebRtcCheck()),
                    ),
                    ClaudeDeviceCard(
                      localEnv: state.localEnv,
                      isScanning: state.isScanning,
                    ),
                    ClaudeStatusBoardCard(
                      board: state.statusBoard,
                      onRefresh: () => unawaited(notifier.refreshStatusBoard()),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
