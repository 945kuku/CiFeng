<p align="center"><img src="client/assets/cifeng.png" width="88" alt="词逢标志"></p>
<h1 align="center">词逢 CiFeng</h1>
<p align="center"><strong>不必一次记住，只需不断重逢。</strong></p>
<p align="center">在电脑上整理考研词表，在手机上接着复习。单台设备离线学习无需注册。</p>
<p align="center"><strong><a href="https://github.com/945kuku/CiFeng/releases">全部版本</a></strong>　·　<a href="docs/START.md">安装与连接</a>　·　<a href="samples/README.md">词表模板</a>　·　<a href="docs/USER.md">学习指南</a></p>

<p align="center">
  <strong>v1.0.2</strong>　<a href="https://github.com/945kuku/CiFeng/releases/download/v1.0.2/CiFeng-1.0.2-android.apk">↓ Android APK</a>　·　<a href="https://github.com/945kuku/CiFeng/releases/download/v1.0.2/CiFeng-1.0.2-win-x64.msi">↓ Windows 安装版</a>　·　<a href="https://github.com/945kuku/CiFeng/releases/download/v1.0.2/CiFeng-1.0.2-win-x64.zip">↓ Windows 免安装版</a>
</p>

## 从 5 个单词开始

1. **导入**　首次打开是空词库。下载 [5 词演示文件](https://raw.githubusercontent.com/945kuku/CiFeng/main/samples/WordFlow-example.json)，在「词库」选择导入，预览后确认。自己的词表也可以用 Excel、CSV、TXT 或 JSON。
2. **回忆**　圈选要学的词。看到 *recall* 时，先试着说出意思，再揭晓释义、搭配和例句。
3. **复习**　按这一次的回忆情况打分。词逢会安排下次复习，你也可以给容易混淆的词加标签、收藏或写笔记。

<p align="center">
  <img src="docs/screens/final-home.png" width="22%" alt="Android 今日学习进度">
  <img src="docs/screens/desktop-library.png" width="74%" alt="Windows 词库中的释义和例句">
</p>
<p align="center"><sub>Android 今日学习 · Windows 词库（旧版 WordFlow 界面）</sub></p>

## 选择安装包

前往 **[Releases 发行页](https://github.com/945kuku/CiFeng/releases)**，在对应版本的 **Assets** 中选择一个客户端。顶部直链对应 v1.0.2。

| 设备 | 选择 | 怎么用 |
| --- | --- | --- |
| Android 7.0 及以上 | Android · APK | 在手机上打开安装包 |
| Windows 10 / 11 x64 | Windows · MSI | 安装到当前用户，从开始菜单打开 |
| Windows 免安装 | Windows · ZIP | 完整解压，保留相邻文件，运行 `词逢.exe` |

Windows 安装包未做商业代码签名。请从本项目下载，并将 `Get-FileHash` 的结果与同一版本的 `SHA256SUMS.txt` 对照。升级或卸载前请先[备份学习记录](docs/BACKUP.md)。

## 在手机和电脑之间续学

**只在一台设备学**　访客模式可离线使用，无需数据库、服务器或 AI 密钥。可另行[导入离线语音包](docs/VOICE.md)。个人词表和音频不随安装包分发。

**两台设备接着学**　在 Windows 电脑上运行可选的 WordFlow 1.0.0 同步服务，需要 JDK 21 或 25 和 MySQL 8.4。按[连接指南](docs/START.md)核对证书，两端登录同一账号后，在一端导入词表。离开电脑前确认待传数量为零。

客户端自 1.0.2 起由 WordFlow 更名为词逢，保留应用标识、本地数据目录和同步协议。

## 开发与验证

[Flutter 客户端](client/) · [Spring Boot 服务端](server/) · [部署脚本](deploy/) · [构建说明](docs/BUILD.md) · [版本记录](CHANGELOG.md)

Windows x64 与 Android API 36 模拟器已完成双向同步和断线恢复测试，模拟器覆盖安装保留了进度。Windows 程序已验证启动和退出，MSI 已解包核对。实体手机、真实家庭 Wi-Fi、交互式安装卸载、不同语音包、容器及云部署仍待验证。详见[测试报告](tests/README.md)。

<details>
<summary>技术文档与签名备份</summary>

[技术选型](docs/DESIGN.md) · [数据库](docs/DATABASE.md) · [接口](docs/API.md) · [同步规则](docs/SYNC.md) · [复习调度](docs/SCHEDULE.md) · [云部署](docs/CLOUD.md)

自行构建时，请单独备份本机 `.local/signing` 下的签名材料及密码。换机前确认备份可用，后续 Android 覆盖升级需要沿用原签名。签名材料不随源码分发。

</details>

## 使用许可

个人可免费学习、自用、修改自用及自建个人同步服务。禁止商用，未经授权请勿重新分发。欢迎分享[项目主页](https://github.com/945kuku/CiFeng)。详见[个人非商业使用许可](LICENSE.md)和[隐私说明](docs/PRIVACY.md)。
