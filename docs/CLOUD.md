# 可选的容器与 HTTPS 部署

仅在自己控制的主机上部署。默认本地方案见 [启动](START.md)。本次没有购买、部署公网资源或上传用户数据。

1. 将服务包完整解压，保持 deploy 与 server 平级。主机需 Docker Engine 和 Compose。进入 deploy，复制 .env.example 为 .env，设置两个不同的高强度随机密码 WF_ROOT_PASSWORD、WF_DB_PASSWORD，限制文件读取权限。确认 JAR 对容器 UID 10001 可读。
2. 在外网隔离的环境暂设 WF_REGISTRATION=true，执行下面命令。Compose 等待数据库就绪，Flyway 自动迁移。MySQL 仅在内部网络，主机回环默认映射 8787。
3. 配置受信 HTTPS 后通过客户端建号，立即改回 WF_REGISTRATION=false 并执行 `docker compose up -d --force-recreate server`。数据库密码仅用于初始建库，已有卷改密需在数据库内同步轮换。

```sh
docker compose config -q
docker compose up -d
docker compose ps
curl http://127.0.0.1:8787/api/health
```

若日后确需外网，先准备自己的域名与 DNS，替换 Caddyfile.example 的示例域名。使用主机上的 Caddy，验证配置 `caddy validate --config Caddyfile.example --adapter caddyfile`，再依照主机服务配置启用。只转发 /api/*，限制请求体和认证频率，禁止日志采集 Authorization 与正文。反向代理后应用可能共用同一个来源限额。限制外部访问到预期 HTTPS 入口，证书签发所需端口按所选方式配置。不要暴露数据库或 8787。客户端使用域名 HTTPS 和系统信任链。

升级前先做一致性数据库备份并演练恢复，在副本验证迁移。`docker compose down` 保留命名卷，切勿附加 -v。Windows 备份脚本面向本机独立实例，容器需单独安排 MySQL 备份。镜像已锁定摘要，升级时重新评估补丁与兼容性。

已通过 Compose 配置解析。容器启动、Caddy 校验和公网证书签发尚未实测。参考 [Compose 启动顺序](https://docs.docker.com/compose/how-tos/startup-order/) 和 [Caddy handle](https://caddyserver.com/docs/caddyfile/directives/handle)。
