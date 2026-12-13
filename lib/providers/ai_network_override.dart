import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

typedef NetworkBaseline = ({Mode mode, bool tun, bool proxy, bool pac});

class AiNetworkOverride extends Notifier<NetworkBaseline?> {
  @override
  NetworkBaseline? build() => null;

  void begin(PatchClashConfig clash, NetworkProps network) {
    state ??= (
      mode: clash.mode,
      tun: clash.tun.enable,
      proxy: network.systemProxy,
      pac: network.pacMode,
    );
  }

  void finish() => state = null;
}

final aiNetworkOverrideProvider =
    NotifierProvider<AiNetworkOverride, NetworkBaseline?>(
      AiNetworkOverride.new,
    );

extension NetworkRestore on NetworkBaseline {
  PatchClashConfig restoreClash(PatchClashConfig current) => current.copyWith(
    mode: current.mode == Mode.global ? mode : current.mode,
    tun: current.tun.enable ? current.tun.copyWith(enable: tun) : current.tun,
  );

  NetworkProps restoreNetwork(NetworkProps current) => current.copyWith(
    systemProxy: current.systemProxy && proxy,
    pacMode: current.pacMode || pac,
  );
}
