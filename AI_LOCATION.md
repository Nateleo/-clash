# Chrome 专用窗口

入口在「Claude 环境监测」页顶部，面向 macOS 和 Windows。仅支持 Google Chrome 桌面正式版。启动代理并在 GLOBAL 策略组选好节点后，直接点击「启动 Chrome」即可自动配置并打开专用窗口。也可以先点「一键配置环境」查看出口城市，确认后再点「启动 Chrome」。未找到 Chrome 时提示安装并停止操作。首次使用 TUN 可能要求系统授权。临时启用全局代理、系统代理及 TUN 会影响其他应用的网络。

## 定位覆盖范围

| 使用场景 | 本版本的行为 |
| --- | --- |
| Clash 新开的独立 Chrome 窗口 | 禁用网页原生定位。在允许定位的安全页面中，网页调用单次定位和持续定位接口时只收到出口城市附近的模拟坐标。时区与 Intl 日期和数字格式按出口设置。 |
| 该独立实例内的新标签页 | 在页面运行前应用相同的定位限制。模拟接口未生效时，原生定位仍被拒绝。页面配置失败时停止专用实例。 |
| 日常浏览器、Safari、Claude Desktop、Claude Code、其他原生软件 | 使用各自的系统定位权限及区域设置。不会收到专用窗口的模拟位置。 |
| 系统时间与时区 | 保持系统原值。专用窗口以出口的 IANA 时区计算日期偏移，随夏令时变化。 |
| 中文、字体与日常浏览器的登录数据 | 不修改用户配置。专用窗口使用新建的临时配置目录，不复用原浏览器的个人偏好或登录状态。 |

专用窗口使用独立的临时配置文件，默认拒绝网页原生定位权限。Chrome 对外报告的原生定位权限仍是拒绝状态。网站若先检查权限，可能显示「无法定位」。浏览器策略禁用定位的页面不会收到模拟坐标。

位置数据来自 IP 地理数据库，只能估计出口城市。模拟坐标保留两位小数，浏览器报告的估算精度设为 10 公里。精度字段不保证真实位置落在这个距离以内。其他定位手段、跨进程页面和独立服务进程不在此次验证范围内。连接、地区信息和第三方评分均不能证明账号可用。

## 打开和取消

1. 应用保存本次操作前的模式、系统代理、PAC 和 TUN 开关。临时值不写入长期配置。若系统已有其他代理占用或本地端口启用认证，流程可能停止并提示检查。
2. 应用读取系统代理和前往 `1.1.1.1` 的路由，对该地址的 443 端口建立一条无显式代理的 TLS 连接。在内核的连接表中核对源端口、目的地址和 GLOBAL 代理链。失败时显示对应的检查步骤，有可用的 TUN 启动日志时显示内核错误。
3. 通过当前 Clash 端口向 `claude.ai/cdn-cgi/trace` 查询出口 IP，向 `api.ipapi.is` 查询该 IP 的城市、经纬度和时区，必要时改查 `ipwho.is`。不会把真实设备定位作为缺失数据的回退值。
4. 使用进程间管道控制新建的浏览器实例，不开放远程调试端口。在本机回环页面分别验证原生定位被拒绝、单次定位与持续定位返回模拟坐标、取消监听有效，以及时区、偏移和区域格式一致。自检不要求真实定位权限。再次确认出口仍一致后才导航到 Claude。
5. 每两秒检查应用代理设置和所选节点，每三十秒重新查询 Claude 出口 IP。出现设置变化、出口变化或出口查询失败时，关闭专用窗口并申请恢复原网络设置。网络变化到复检之间有时间差。
6. 点击「一键取消配置」或关闭专用浏览器，会结束该独立浏览器实例并删除它的临时配置目录，包括该窗口的登录状态。请先保存未提交内容。原来已启动的代理会继续运行。异常断电、系统强制结束进程等情况下无法保证临时文件都已清理。

## 系统级定位调研

- [Apple Xcode 模拟定位说明](https://developer.apple.com/documentation/xcode/simulating-location-in-tests)将该能力用于测试计划与 UI 自动化。未找到普通 macOS 桌面客户端可调用、能统一覆盖所有第三方应用的公开接口。
- [Windows GeolocationProvider](https://learn.microsoft.com/en-us/uwp/api/windows.devices.geolocation.provider.geolocationprovider)可影响使用 Windows 地理位置服务的应用。微软要求受限能力 `runFullTrust` 和 Limited Access Feature 解锁授权。没有在安装程序中加入这一能力。[默认位置](https://learn.microsoft.com/en-us/uwp/api/windows.devices.geolocation.geolocator.defaultgeoposition)只表示手工输入的默认值，不能保证覆盖其他位置来源。
- [Chrome Sensors](https://developer.chrome.com/docs/devtools/sensors) 和 [DevTools Emulation](https://chromedevtools.github.io/devtools-protocol/tot/Emulation/) 提供浏览器内模拟。浏览器版本和组织策略可能限制其使用。

## 复测

下面的测试需要本机已安装 Google Chrome，只打开使用模拟数据的无界面临时 Chrome，检查初始页和新标签页，使用本地回环页面。它不会启动真实的 Clash 内核、切换代理、访问 Claude 账号或修改机器的系统时区。

```sh
FLCLASH_TEST_AI_BROWSER=1 flutter test test/features/claude_env/location_session_test.dart
```

Windows PowerShell 可以在本次终端会话中设置 `$env:FLCLASH_TEST_AI_BROWSER='1'` 后运行同一条 `flutter test` 命令。

发布前仍需在独立测试机核实 Windows 浏览器管道、Windows 网卡和代理读回、macOS 真实 TUN 授权和代理接管、换节点与还原，以及受管设备拒绝操作时的反馈。
