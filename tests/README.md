# 1.0.0 验收记录

2026-12-15 至 16 日，Windows x64、Android API 36 x86_64 专用模拟器、隔离 MySQL 8.4.13。测试入口和正式入口单独构建。以下耗时仅代表本次机器。

| 检查 | 实际结果 |
|---|---|
| Maven clean verify | HttpIntegrationTest 4 项通过，无失败、跳过。涵盖鉴权、越权、幂等与事务等 |
| flutter analyze --no-pub | 无问题 |
| flutter test --no-pub --reporter expanded | 31 项通过，含一项仅在本机运行的导入测试，公开源码不含该项 |
| test/performance.dart、test/samples_export.dart | 2 项通过。5000 词、20000 次评价，导入 630 ms，首次统计 98 ms，单次评价加统计 3264 μs |
| APK | lib/main.dart Release，apksigner v2 验证通过，minSdk 24、target 36，三种 ABI 均有 Flutter、应用和 SQLite |
| Windows | 正式 x64 目录隐藏启动，核实 WordFlow 窗口、随包 Flutter 与 SQLite DLL、本地库和正常 WM_CLOSE 退出。重复启动的第二进程退出。隐藏模式未验证前台焦点 |
| MSI | WiX 4.0.6 打包，msiexec /a 在临时目录展开，24 个文件逐一 SHA-256 与便携目录相同 |
| 服务发布目录 | Windows PowerShell 5.1 自动定位 JAR，全新路径初始化、TLS 验证、禁止注册返回 403、清理初始化文件并停服成功 |
| 备份 | MySQL 临时库恢复 1 个测试账号及 141 条操作，令牌为 0。再导出哈希一致 |
| Compose | config -q 通过，仅静态解析 |

## 场景

- client/test/import_test.dart 以隔离库导入 100 行 XLSX，重复新增 0，跨书复用、错误行、冲突、缺失、四种格式和备份损坏检查通过。
- learning、integrity、replay、widget、ui 测试覆盖空库、近 7 天模糊词、练习、四档正式评价、撤销、时区和跨午夜、FSRS 切换、磁盘重启、并发归并、时钟偏移、账号切换、写入失败、键盘、窄屏和大字号。无密钥完成阅读提示、粘贴、查词、收藏和摘词。
- 正式 Android 入口通过系统文件选择器导入 5 个原创演示词，完成一个，强制停止后回到第 2 个。最终多架构 APK 通过 adb install -r 覆盖安装，冷启动 799 ms，跨日显示 1/5。
- scripts/test-relay.ps1 使用两个平台的联调入口、独立 SQLite、真实 HTTPS 和 MySQL。模拟器经 10.0.2.2 到主机，先 15/30，电脑接完后手机看到 30/30。停服务后各有 7 条待传，重新打开本地库再恢复服务。共 34 条原始评价，同轮重叠和撤销各抵消 1 条，32 条有效，两端游标 148，排期、难度、稳定性与编辑结果一致。测试后停止专用服务。

## 未实测与复验

- 真机和家庭 Wi-Fi 仍需按[连接指南](../docs/START.md)核对证书、离线跨日、双向接力和网络恢复。模拟器回环不覆盖真实路由、防火墙、厂商省电与 ARM 设备。
- Windows 交互安装、开始菜单、前台唤醒、卸载保留数据及不同设备的英美音实际听感待测。未进行 Docker Engine、Caddy、公网或云端运行。
- 在隔离工作区执行[完整构建](../docs/BUILD.md)。联调后务必重建正式入口。仅专用测试 AVD 可运行 test-relay.ps1，切勿对个人设备运行测试脚本。

[Android 揭晓](../docs/screens/android-answer.png) · [Android 跨日续学](../docs/screens/final-home.png) · [桌面演示](../docs/screens/desktop-home.png)
