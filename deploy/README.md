# WordFlow 同步服务 1.0.0

在解压后的服务包根目录打开 docs/START.md，查看安装、手机连接和排障步骤。需要 JDK 21 或 25、MySQL 8.4 命令行程序及 Windows curl。服务端程序位于 server/target/wordflow-server-1.0.0.jar。

- 本机试用可双击 deploy/windows/start-local.cmd。
- 手机接力可双击 deploy/windows/start-lan.cmd，选择可信家庭网络的私网地址。通过可信渠道把公开 PEM 复制给手机并核对指纹。切勿分享私钥或数据库密码。
- 默认实例用 deploy/windows/stop.cmd 停止。注册个人账号后按 docs/START.md 关闭注册。备份恢复见 docs/BACKUP.md。
- 容器配置见 deploy/compose.yaml、deploy/.env.example 和 docs/CLOUD.md。此包不含数据库、用户配置或个人词表。
