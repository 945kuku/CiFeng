# 从源码构建

本次环境为 Windows x64、Git 2.56、PowerShell 7、Flutter 3.50.3、Dart 3.14.3、Visual Studio 2026 C++ 桌面工具及 CMake、JDK 25.0.2、Maven 3.9.16。Java 目标 21。Android SDK 36、Build Tools 36.0.0、NDK 28.2.13676358、Gradle wrapper 9.5.0。SQLite 源码和校验见 client/vendor。依赖见 pubspec.lock、pom.xml 与 Gradle 配置。

在工程根目录执行。源码打包使用人工审核的 scripts/public-files.txt，新增文件请先核对[隐私说明](PRIVACY.md)。安装上述工具并配置 JAVA_HOME、ANDROID_HOME 和 PATH，接受自己使用的 SDK 许可。脚本优先使用 .tools/flutter 和 .tools/android，单独设置 Pub、Gradle、Maven 缓存。初次运行需要网络。将 WiX 4.0.6 安装到项目的 .tools/wix。

```powershell
dotnet tool install wix --version 4.0.6 --tool-path .tools/wix
. .\scripts\env.ps1
flutter doctor -v
.\scripts\build.ps1
.\scripts\release.ps1 -UseVerifiedBuild
```

build 顺次执行 Maven clean verify、Flutter 锁定依赖、分析、主测试、性能和样例测试、Windows 与 Android 正式入口及签名验证，日志在 .local/final-*.log。缓存完整时可用 -Offline 跳过 Maven 和 Pub 在线解析，Flutter 与 Gradle 仍需预先缓存。release 默认重建，-UseVerifiedBuild 校验刚才生成的三个主二进制的哈希。重复发布前先归档 dist，禁止混入旧文件。只更新源码包和校验清单可执行 `./scripts/source.ps1 -Version 1.0.2 -Separate`，输出到 dist/public，避免与旧版混放。

Android 首次生成 .local/signing/wordflow.p12 与 password.dpapi，后者绑定本机当前用户。请保留原签名并单独做安全的可恢复密钥备份，换机前确认密码可用。丢失原签名将无法直接覆盖升级。不要把私钥打入源码包。Windows MSI 按用户安装，未做商业签名。

联调见 scripts/test-relay.ps1，需要独立 MySQL、专用模拟器及本地测试配置。联调和截图入口会占用正式输出路径，之后必须重跑 build。禁止在个人数据库上跑测试。
