# 一键配置环境

在 macOS 或 Windows 上启动代理，在 GLOBAL 策略组选择可用节点，然后打开「Claude 环境监测」页。首次启用虚拟网卡（TUN）时，系统可能要求授权。

| 操作 | 效果 |
| --- | --- |
| 一键配置环境 | 临时开启全局模式、系统代理、TUN 严格路由与 DNS 劫持（强制 fake-ip 与经 GLOBAL 节点解析的 DoH 并关闭 IPv6）、拦截进入内核的 WebRTC UDP 握手，将本机系统时区同步为出口 IP 所在时区，验证路由、UDP 拦截与无 DNS 泄露，并自动刷新检测评分。无需安装 Chrome。 |
| 启动 AI 专用 Chrome | 用独立的临时配置打开 Google Chrome 桌面正式版（保留网页虚拟定位、时区、语言及 WebRTC 禁用策略）。尚未配置时，先检查浏览器是否安装，再自动完成上述网络与系统时区配置。单独关闭这个窗口会保留配置。 |
| 一键取消配置 | 关闭专用窗口，清理其临时目录和登录状态，撤销本次网络、DNS/TUN 临时覆写、UDP 拦截、代理环境变量并恢复原系统时区，完成后自动刷新检测结果。原来已运行的代理继续运行。请先保存窗口内未提交的内容。 |

## 网络接管与还原

- 程序保存当前模式、系统代理、PAC 和 TUN 开关，并在激活期间通过运行时覆写启用 TUN `strict-route`、`dns-hijack`（`any:53` 与 `tcp://any:53`）、`fake-ip` 与经过 `#GLOBAL` 的 DoH 上游、关闭 IPv6 并禁用 `system://` DNS 追加。临时配置不写入长期偏好。系统代理已经打开时，程序也会重新写入当前混合端口。若系统读回的地址或端口不符，会再试一次。代理端口开启身份验证时，自动配置会停止。
- 系统代理首次接管时，macOS 按网络服务记录 HTTP、HTTPS、SOCKS、PAC、自动发现和绕过列表，Windows 记录 WinINET 各连接的设置。手动代理接管期间停用自动配置和自动发现。关闭系统代理时尝试恢复原设置。若配置前 FlClash 已经接管系统代理，取消后继续使用原先的 FlClash 模式。
- 程序读取前往 `1.1.1.1` 的路由，确认虚拟网卡及内核的 UDP 拦截状态，推送上述临时 DNS/TUN 配置后向 `1.1.1.1:443` 建立测试 TLS 连接核对 GLOBAL 代理链，随后刷新本地 DNS 缓存、查询出口 IP 与目标时区，并执行快速 STUN 与 DNS 泄露复检。若仍检测到 WebRTC UDP 泄露或 DNS 泄露，立即回滚并弹窗报错。
- 验证通过后，程序将本机系统时区切换为出口 IP 所在 IANA 时区（macOS 通过管理员授权临时关闭自动时区并调用 `systemsetup -settimezone`；Windows 通过 `tzutil /s` 切换对应 Windows 时区 ID，必要时提权重试），再同步已存在且指向本机旧端口的 `HTTP_PROXY`、`HTTPS_PROXY` 和 `ALL_PROXY`。取消配置或应用正常退出时自动恢复原系统时区（包括 macOS 自动时区开关）、原 DNS/TUN 配置与原环境变量。
- 每两秒检查所选节点和应用内代理设置。如果停止代理、切换节点或更改关键设置，程序会结束配置并自动还原。快照保存在内存中，断电、强制退出和系统拒绝写入时可能无法完整还原。

## WebRTC UDP

整机配置生效时，进入 Clash 内核的 UDP 包会按报文头和长度检查。符合 STUN/TURN 格式的握手包会被丢弃，端口不限。普通 UDP 保持原有转发方式。依赖 STUN/TURN 的语音、视频或点对点应用可能切换到 TCP 或无法连接。此规则无法覆盖绕过 TUN 的流量、已经建立的媒体连接或无法识别的加密封装。

AI 专用 Chrome 还会使用 `disable_non_proxied_udp` 限制 WebRTC 直连，并使用本机 HTTP 代理。打开目标页前，程序在回环页收集 ICE 候选，不配置外部 STUN 服务器。发现 UDP 候选或检查超时会关闭该窗口并报错。该检查不证明其他软件的所有流量均被拦截。

环境监测不再自动发起外部 STUN 探测。仅在未启用一键配置时提供手动深度查询。该查询会主动向第三方 STUN 服务发送 UDP 数据包。

## 定位覆盖范围

| 使用场景 | 本版本的行为 |
| --- | --- |
| Clash 新开的独立 Chrome 窗口 | 禁用网页原生定位。在允许定位的安全页面中，网页调用单次定位和持续定位接口时只收到出口城市附近的模拟坐标。时区与 Intl 日期和数字格式按出口设置。 |
| 该独立实例内的新标签页 | 在页面运行前应用相同的定位限制。模拟接口未生效时，原生定位仍被拒绝。页面配置失败时停止专用实例。 |
| 日常浏览器、Safari、Claude Desktop、Claude Code、其他原生软件 | 使用各自的系统定位权限及区域设置。不会收到专用窗口的模拟位置。 |
| 系统时间与时区 | 一键配置期间切换本机系统时区（macOS 临时关闭自动时区后设置对应时区，Windows 切换 `tzutil` 时区），取消配置时恢复原值；专用窗口同时以出口 IANA 时区锁定 Intl 偏移。 |
| 中文、字体与日常浏览器的登录数据 | 不修改用户配置。专用窗口使用新建的临时配置目录，不复用原浏览器的个人偏好或登录状态。 |

专用窗口使用独立的临时配置文件，默认拒绝网页原生定位权限。Chrome 对外报告的原生定位权限仍是拒绝状态。网站若先检查权限，可能显示「无法定位」。浏览器策略禁用定位的页面不会收到模拟坐标。

位置数据来自 IP 地理数据库，只能估计出口城市。模拟坐标保留两位小数，浏览器报告的估算精度设为 10 公里。精度字段不保证真实位置落在这个距离以内。其他定位手段、跨进程页面和独立服务进程不在此次验证范围内。连接、地区信息和第三方评分均不能证明账号可用。

## 专用窗口启动检查

1. 仅在启动专用窗口时，通过当前代理端口访问 `claude.ai/cdn-cgi/trace` 查询出口 IP，再向 `api.ipapi.is` 查询该地址的城市、经纬度和时区，必要时使用 `ipwho.is`。无法确认时停止打开窗口。
2. 应用使用进程间管道控制独立 Chrome，不开放远程调试端口。在本机回环页面验证原生定位拒绝、模拟位置、持续定位及取消、时区、偏移、区域格式与 WebRTC UDP 限制。再次核实出口后才进入 Claude。安装、定位或浏览器自检失败时，已验证的网络配置继续生效。
3. 专用窗口运行时，每三十秒重新查询 Claude 出口 IP。发现出口变化或查询失败时，关闭专用窗口并申请还原网络设置。网络变化到复检之间有时间差。

## 系统级定位调研

- [Apple Xcode 模拟定位说明](https://developer.apple.com/documentation/xcode/simulating-location-in-tests)将该能力用于测试计划与 UI 自动化。未找到普通 macOS 桌面客户端可调用、能统一覆盖所有第三方应用的公开接口。
- [Windows GeolocationProvider](https://learn.microsoft.com/en-us/uwp/api/windows.devices.geolocation.provider.geolocationprovider)可影响使用 Windows 地理位置服务的应用。微软要求受限能力 `runFullTrust` 和 Limited Access Feature 解锁授权。没有在安装程序中加入这一能力。[默认位置](https://learn.microsoft.com/en-us/uwp/api/windows.devices.geolocation.geolocator.defaultgeoposition)只表示手工输入的默认值，不能保证覆盖其他位置来源。
- [Chrome Sensors](https://developer.chrome.com/docs/devtools/sensors) 和 [DevTools Emulation](https://chromedevtools.github.io/devtools-protocol/tot/Emulation/) 提供浏览器内模拟。浏览器版本和组织策略可能限制其使用。

## 复测

下面的测试需要本机已安装 Google Chrome，只打开使用模拟数据的无界面临时 Chrome，在本地回环页验证首个标签页和新标签页的模拟定位、时间和 WebRTC UDP 限制。它不会启动真实的 Clash 内核、切换代理、访问 Claude 账号或修改机器的系统时区。

```sh
FLCLASH_TEST_AI_BROWSER=1 flutter test test/features/claude_env/location_session_test.dart
```

Windows PowerShell 可以在本次终端会话中设置 `$env:FLCLASH_TEST_AI_BROWSER='1'` 后运行同一条 `flutter test` 命令。

发布前仍需在独立测试机核实 Windows 浏览器管道、Windows 网卡和代理读回、macOS 真实 TUN 授权和代理接管、换节点与还原，以及受管设备拒绝操作时的反馈。
