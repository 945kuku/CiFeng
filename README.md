# 词逢 CiFeng

**不必一次记住，只需不断重逢。**

[个人非商业使用许可](LICENSE.md) · 个人可以免费背词、学习源码、修改自用和自建个人同步服务。禁止商用。欢迎分享项目链接，其他分发权限请查看许可。

Android 和 Windows 客户端自 1.0.2 起由 WordFlow 更名为词逢。保留原应用标识和本地词库路径，继续兼容 WordFlow 1.0.0 同步服务。支持[导入离线语音包](docs/VOICE.md)。个人词表与音频独立保管，不随程序分发。

给考研英语学习者的 Android 与 Windows 离线词库。自己圈选单词，先回忆再揭晓，评价后自动前进。需要跨设备时，可让家里的 Windows 电脑提供 HTTPS 同步。首次启动为空库，学习与手动阅读均无需 AI 密钥。

**[安装与手机连接](docs/START.md) · [日常学习](docs/USER.md) · [导入模板](samples/README.md) · [备份与恢复](docs/BACKUP.md)**

![旧版 Windows 首页，隔离演示数据](docs/screens/desktop-home.png)

## 从哪里开始

发布目录为项目根目录下的 `dist/`。单独下载源码包时不含编译产物，见[构建方式](docs/BUILD.md)。先与 dist/SHA256SUMS.txt 核对所用文件。

| 用途 | dist 中的文件 |
|---|---|
| 安装到 Windows 当前用户 | 词逢-1.0.2-win-x64.msi |
| 免安装 | 词逢-1.0.2-win-x64.zip，整包解压后运行 词逢.exe |
| Android 7.0 及以上 | 词逢-1.0.2-android.apk |
| Windows 本地与局域网服务 | WordFlow-1.0.0-server.zip，内含 server/target/wordflow-server-1.0.0.jar |
| 继续开发 | WordFlow-1.0.2-source.zip |

仅离线使用时打开客户端导入自己的词表即可。同步服务需 JDK 21 或 25 与 MySQL 8.4。首次接力请在可信家庭网络使用服务包中的 deploy/windows/start-lan.cmd，核对公开证书指纹，两端使用同一地址和账号。离开电脑前确认待传数量为零。

## 验证范围

Windows x64 与 Android API 36 模拟器完成双向接力和停服恢复。正式 APK 在模拟器覆盖安装后保留进度。Windows 正式程序已验证加载和退出，MSI 已逐文件解包核对，无商业代码签名。实体手机、真实家庭 Wi-Fi、交互式安装卸载、不同语音包、容器及云部署仍待验证。详见[测试报告](tests/README.md)。

## 工程导航

- client 为 Flutter 客户端，server 为 Spring Boot 同步服务，deploy 为本地脚本与容器配置，scripts 为构建和联调工具。
- [技术选型](docs/DESIGN.md) · [数据库](docs/DATABASE.md) · [API](docs/API.md) · [同步规则](docs/SYNC.md) · [调度](docs/SCHEDULE.md) · [可选云部署](docs/CLOUD.md)
- [隐私说明](docs/PRIVACY.md) · [变更](CHANGELOG.md)

签名材料保存在项目本地 .local/signing，未随源码分发。保留原签名及受当前 Windows 用户保护的密码，换机前另做安全备份，以免后续 APK 无法覆盖升级。
