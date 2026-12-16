# 设计决策

## 使用场景

每天 30 分钟可拆开用。首屏优先显示本轮位置和下一步，空库引导使用自己的词表。桌面键盘和手机触屏操作同一学习状态机。揭晓前不展示答案，学习事件只在用户主动评价后写入。练习与正式复习分别统计。阅读生成提示词仅本地执行。

## 技术选择与边界

首选 Flutter 稳定版、Material 3、Dart、SQLite。客户端可独立运行，网络仅用于用户配置的同步地址。平台能力（凭据、文件、语音）与领域逻辑隔离。后端使用 Spring Boot 活跃维护分支、Spring Security、Flyway、MySQL 8.4 和参数化 JDBC；同步以少数追加与分页语句为主，直接管理事务与行锁。对照 [Spring 支持列表](https://github.com/spring-projects/spring-boot/wiki/) 和本机 Java 版本选型。

## 数据一致性

账号隔离，词条与笔记分离。词书成员指向可跨书复用的词条。写入时原子持久化操作和同步状态，基于不可变事件重放，撤销追加补偿，删除留标记。每个学习会话有稳定的顺序与 ID，逐卡完成标记合并。时间戳用 UTC，学习日按用户时区计算，设备时间偏差按服务端时间校正。客户端只和同步 API 交互。

## 测试边界

单测使用合成数据和临时目录，联调使用独立端口及隔离数据库。原表不写，未填值保持未知；导入快照和真实学习事件分开。任何构建状态都不替代设备操作证据。
## 已锁定工具链

- [Flutter 归档](https://docs.flutter.dev/install/archive) 的 3.50.3 与 Dart 3.14.3，Riverpod、GoRouter、Dio、Material 3。用 sqlite3 3.9.3 直接控制事务，避免 ORM 和代码生成另行维护两套事件对象。平台通道提供文件、拖放、语音与安全凭据，减少 Windows 对开发者模式的依赖。
- [Spring Boot 4.1.3 的系统要求](https://docs.spring.io/spring-boot/4.1/system-requirements.html) 支持 Java 21 和 25。3.x 社区常规维护结束，采用 4.1 分支。编译目标 Java 21，验证环境 JDK 25.0.2、Maven 3.9.16。
- [Open Spaced Repetition 的 Dart FSRS](https://pub.dev/packages/fsrs) 2.0.1，MIT。pub.dev 上此版本发布于 2025-06-20，发布频率有限，发布者标识未验证。源码核对 UTC、显式复习时刻和禁用扰动能力，依赖和调度版本都锁定。不同版本需单独实现兼容重放，禁止直接替换。
