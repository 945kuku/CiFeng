# HTTPS API · 协议 1

[OpenAPI 3.0.3](openapi.json) 描述传输结构，操作载荷的逐项校验见 server/src/main/java/app/wordflow/Journal.java。基址为已核验证书的服务地址加 `/api`。JSON 使用 UTF-8，时间为 UTC 毫秒。提交时带 Content-Type: application/json 和已知 Content-Length，请求体最多 1,500,000 字节。

| 请求 | 输入 | 成功 |
|---|---|---|
| GET /health | 无 | 200，protocol=1、serverTime |
| POST /auth/register | username、password | 200，userId、username、token、expires |
| POST /auth/login | 同上 | 同上 |
| POST /auth/logout | Bearer | 204，撤销当前令牌 |
| POST /sync | Bearer 和交换体 | 200，返回一页增量 |

受保护请求加 `Authorization: Bearer <token>`。用户名转小写，允许字母、数字、下划线、连字符，3–32 位。口令至少 10 字符且 UTF-8 不超过 72 字节。令牌默认有效 60 天。请勿把令牌、密码或正文写进日志。

首次只拉取的示例，owner 换为登录返回的 userId，device 为持久的本机 UUID，clientTime 换为当前时间。

```json
{"owner":"00000000-0000-4000-8000-000000000001","device":"00000000-0000-4000-8000-000000000002","cursor":0,"clientTime":1797379200000,"operations":[]}
```

空库响应示例

```json
{"cursor":0,"serverTime":1797379200012,"more":false,"ack":[],"changes":[]}
```

operations 中各项包含 owner、id、device、kind、key、at、effective、data。例如偏好操作使用 kind=settings、key=goal、data 为 `{"value":20}`。id 为小写 UUID。ack 与 changes 都是完整操作列表，可能重叠。more 为 true 时用返回的 cursor 继续请求。详见[同步](SYNC.md)。

400 检查请求格式和游标，401 重新登录，403 检查归属或注册开关，409 检查用户名或重复 ID 内容，413 缩小请求，429 等待后重试。网络错误沿用原操作 ID。
