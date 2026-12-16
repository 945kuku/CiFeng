# WordFlow 客户端

Android 和 Windows 共用 lib/main.dart。controller.dart 管理身份、同步和应用生命周期。core 下的 store 持久化操作，projection 合并事件，schedule 负责排期，insights 统计，transfer 和 tabular 处理词表。ui 通过 Riverpod 与 GoRouter 组织页面。platform.dart 对接 Kotlin 与 C++ 文件、凭据、语音和网络能力。

在工程根目录按[构建步骤](../docs/BUILD.md)准备环境。测试入口见 [测试报告](../tests/README.md)。test/gallery.dart、test/relay.dart 和 test/native_smoke.dart 仅用于隔离验证，不能分发相应构建产物。
