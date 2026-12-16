# 数据存储

客户端使用 SQLite。Windows 当前用户数据目录为 `%LOCALAPPDATA%\WordFlow`，Android 为应用私有目录。以下为 v1 的事实来源，投影可从日志重建。

| 表 | 键与内容 |
|---|---|
| meta | (scope,name) 唯一，value 保存设备和分区元数据、游标等 |
| ops | (scope,id) 唯一，body 为 JSON，pending 标志与正文原子写入。op_queue(scope,pending) 支持补传 |

词典 word、个人字段 personal、词书 book 及成员 member 分离。session 保存本轮顺序，grade、skip、undo、manual、time 记录动作。settings、article、filter 保存偏好、阅读和筛选。当前进度和统计由客户端重放产生。凭据通过 Android Keystore 和 Windows DPAPI 保护。数据库和备份内容仍需依靠设备权限及磁盘保护。

服务端 MySQL 8.4 由 Flyway 按 server/src/main/resources/db/migration 初始化。已发布迁移禁止修改，新增版本从 V2 开始。

| 表 | 约束及用途 |
|---|---|
| wf_user | UUID 主键，用户名唯一，BCrypt 口令哈希、创建时间和账号最高序号 high_seq |
| wf_token | SHA-256 摘要主键，用户外键、expires_ms 过期索引。退出撤销当前令牌 |
| wf_operation | (owner_id,seq_no) 主键，(owner_id,op_id) 唯一，用户外键。实体索引按账号、类型、实体、序号排序。保存设备、原始及有效毫秒时间、MEDIUMTEXT 载荷 |

只有服务端连接数据库。日志含个人内容，服务管理员可读取，当前无端到端加密。历史会随使用增长，不应直接删行或重排序号。备份与迁移参见 [恢复说明](BACKUP.md)。
