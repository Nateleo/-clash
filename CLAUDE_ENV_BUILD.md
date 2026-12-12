# FlClash v0.9.5 定制升级说明 — 「Claude环境监测」模块

## 1. 功能概览

本分支（`feat/claude-env-monitor`，基于 `concord-net/FlClash` `v0.9.5`）新增了一级导航板块 **「Claude环境监测」**，同时在仪表盘右上角提供一键快捷入口，完整覆盖网络出口、IP 纯净度、本地机器环境、可用性延迟、DNS/WebRTC 泄露及 Claude 官方 90 天运行状态监测；不展示“风险判断标准 / 封号风险矩阵 / 常见问题 / 拓展阅读”四个静态板块。

### 弹窗提醒规则
- 当完整检测结束且满足以下条件时，自动弹出提示框：**「环境检测通过 · 可以使用 Claude」**
  1. 当前 Claude 出口所在地区在 Anthropic 支持列表中；
  2. `ClaudeRiskAssessment.score < 10`（严格低于 10 分）。
- 若风险分 `>= 10` 或出口地区不受支持，则**不弹出**可用提示。

---

## 2. 透明本地风控评分模型

评分引擎实现在 `lib/features/claude_env/claude_risk_engine.dart`（可直接在 `ClaudeRiskWeights` 中调整权重）：

| 维度 | 检测项 | 权重 | 说明 |
|---|---|---:|---|
| 地区受限 | 出口 IP 位于不支持地区（如 CN/HK/MO/RU 等） | `100`（拦截） | 一票否决，禁止弹窗可用 |
| 网络属性 | Tor 出口 | `+45` | 极高匿名风险 |
| 网络属性 | VPN / Proxy 标记 | 各 `+25` | 匿名出口强信号 |
| 网络属性 | 机房 / IDC IP（Hosting / Datacenter） | `+25` | Claude 网页版与登录对机房 IP 敏感 |
| 滥用记录 | 滥用记录（Abuser） / 爬虫（Crawler） | `+20` / `+12` | 历史风控信誉 |
| 强线索* | WebRTC UDP 泄露（公网出口与代理不一致 / 泄露至受限地区） | `+25` / `+35` | 仅勾选「本地环境因素」时计入 |
| 强线索* | DNS 泄露（出口跨国 / 泄露至受限地区） | `+20` / `+30` | 仅勾选「本地环境因素」时计入 |
| 弱线索* | 本地时区与 IP 国家不一致 / 时区位于受限地区 | `+6` / `+7` | 辅助环境线索 |
| 弱线索* | 系统字体推断关联受限地区 | `+6` | 基于宿主机已安装字体推断 |
| 弱线索* | 简体中文语言环境 / 首选语言与 IP 地区不一致 | `+3` / `+4` | 基于系统 Locale |
| 弱线索* | 国产设备品牌 / 国产应用环境特征 | `+4` / `+4` | 辅助环境线索 |

\* 取消勾选「本地环境因素」时，强线索与弱线索不计入总分，仅评估出口 IP 地区、安全属性与滥用记录。

---

## 3. 主要新增与修改文件

- `lib/features/claude_env/`:
  - `claude_env_models.dart` — 监测状态、风险评级（A+ ~ F）与结果数据结构
  - `claude_region_policy.dart` — Claude 支持地区、字体地区推断规则、语言/时区一致性判断
  - `claude_risk_engine.dart` — 透明风控评分引擎（`< 10` 分可用判定）
  - `claude_stun_probe.dart` — 原生 RFC 5389 UDP STUN 探针（WebRTC UDP 泄露检测）
  - `claude_network_probes.dart` — 三路出口 IP、IP 属性与安全检测、可用性测速、DNS 泄露、官方状态看板
  - `claude_local_env.dart` — 轻量原生环境采集（字体、时区、语言、设备、GPU、Canvas/图形指纹）
  - `claude_env_provider.dart` — Riverpod 状态管理与并发调度
  - `claude_env_view.dart` 与各 UI 子卡片组件、`claude_export_image.dart`
- 集成与本地化：
  - `lib/enum/enum.dart`、`lib/common/l10n_labels.dart`、`lib/views/navigation.dart`、`lib/views/dashboard/dashboard.dart`、`lib/features/features.dart`
  - `arb/intl_*.arb` 与 `lib/l10n/l10n*.dart`（全 7 种语言同步更新）
- 单元测试：
  - `test/features/claude_env/` 下共 4 个单元测试文件
  - `test/views/navigation_test.dart`

---

## 4. 本地验证与构建指引

本机已配置 **Flutter 3.50.1 (`Dart 3.14.0`) + Go 1.27.5 + Rust 1.100.1** 工具链（位于 `$HOME/development/flutter/bin`、`$HOME/development/go/bin` 与 `$HOME/.cargo/bin`，并已写入 `~/.zshrc`），子模块也已初始化完成。在其他机器或 CI 中可执行以下命令：

### 初始化子模块并安装依赖
```bash
git submodule update --init --recursive
flutter pub get
```

### 代码规范与静态检查
```bash
dart format --output=none --set-exit-if-changed lib test tool plugins
flutter analyze --no-fatal-infos
bash tool/hooks/test.sh
bash tool/hooks/comment_density.sh
```

### 运行单元测试
```bash
flutter test test/features/claude_env/ test/views/navigation_test.dart test/lint/
```

### 构建安装包（macOS / Windows / Android / Linux）
本仓库已包含完整 `.github/workflows/build.yaml`：
- 推送 `v*` 标签或手动触发 `workflow_dispatch`，即可自动构建 macOS（`.dmg`）、Windows（`.exe` / `.zip`）、Android（`.apk`）与 Linux（`.AppImage` / `.deb` / `.rpm`）。
- 本地构建示例（以 macOS 为例）：
```bash
flutter build macos --release
```
