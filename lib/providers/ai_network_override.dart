import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

typedef NetworkBaseline = ({Mode mode, bool tun, bool proxy, bool pac});

const aiTunDnsHijack = ['any:53', 'tcp://any:53'];

const aiTunOverrideKeys = {
  TunOverrideKey.strictRoute,
  TunOverrideKey.dnsHijack,
};

const aiDnsOverride = Dns(
  enable: true,
  ipv6: false,
  preferH3: false,
  respectRules: false,
  enhancedMode: DnsMode.fakeIp,
  fakeIpRange: '198.18.0.1/16',
  fakeIpFilter: [
    '+.lan',
    '+.local',
    'dns.msftncsi.com',
    'www.msftncsi.com',
    'www.msftconnecttest.com',
  ],
  fakeIpFilterMode: FakeIpFilterMode.blacklist,
  defaultNameserver: ['223.5.5.5', '119.29.29.29', '1.1.1.1', '8.8.8.8'],
  proxyServerNameserver: [
    'https://223.5.5.5/dns-query',
    'https://1.1.1.1/dns-query',
    '223.5.5.5',
  ],
  proxyServerNameserverPolicy: {},
  nameserver: [
    'https://1.1.1.1/dns-query#GLOBAL',
    'https://8.8.8.8/dns-query#GLOBAL',
  ],
  fallback: [],
  nameserverPolicy: {},
  directNameserver: [],
);

const aiDnsOverrideKeys = {
  DnsOverrideKey.enable,
  DnsOverrideKey.ipv6,
  DnsOverrideKey.preferH3,
  DnsOverrideKey.respectRules,
  DnsOverrideKey.enhancedMode,
  DnsOverrideKey.fakeIpRange,
  DnsOverrideKey.fakeIpFilter,
  DnsOverrideKey.fakeIpFilterMode,
  DnsOverrideKey.defaultNameserver,
  DnsOverrideKey.proxyServerNameserver,
  DnsOverrideKey.proxyServerNameserverPolicy,
  DnsOverrideKey.nameserver,
  DnsOverrideKey.fallback,
  DnsOverrideKey.nameserverPolicy,
  DnsOverrideKey.directNameserver,
};

ProfileOverrides applyAiProfileOverrides(ProfileOverrides base) {
  return base.copyWith(
    dns: aiDnsOverride,
    dnsOverrideKeys: {...base.dnsOverrideKeys, ...aiDnsOverrideKeys},
    tun: base.tun.copyWith(strictRoute: true, dnsHijack: aiTunDnsHijack),
    tunOverrideKeys: {...base.tunOverrideKeys, ...aiTunOverrideKeys},
  );
}

PatchClashConfig forceAiGeneralOverrides(PatchClashConfig config) {
  return config.copyWith(
    ipv6: false,
    generalOverrideKeys: {
      ...config.generalOverrideKeys,
      GeneralOverrideKey.ipv6,
    },
  );
}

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
