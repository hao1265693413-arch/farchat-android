# 远聊 FarChat 源码仓库

- Android 端：仓库根目录（Gradle 工程，包名 com.minis.farchat）
- iOS 端：`ios/` 目录（Objective-C UIKit 工程，见 `ios/README.md`）
- 中转服务器：`ios/server/relay.py`（Python3 标准库，支持消息与文件上传）

---

# 远聊 FarChat Android 2.1.0

与 iOS 1.2 同协议的安卓客户端（Java，原生框架，无第三方依赖）。包名 `com.minis.farchat`，minSdk 24 / target 33。

## 功能
- 频道口令 + 昵称 + 服务器地址（默认 `https://ntfy.sh`，可填自建 `http://IP:8080` relay）
- 3 秒轮询，消息按唯一键 `k` 去重（修复同一条消息显示三条）
- 在线人数（20 秒心跳，45 秒超时）、长按撤回、管理员可撤回任何人的消息
- 图片/视频发送与查看（优先自建 relay，失败自动转公共文件站 pomf）
- 管理员权限默认关闭，需密码开启，可撤回任何人的消息
- 头像（自己橙色、对方按昵称彩色首字）、气泡、时间、按天日期分隔（今天/昨天/M月d日）
- 新消息 **系统通知弹窗**（通知渠道「聊天消息」，Android 13+ 会请求通知权限）
- 频道口令一键复制、状态条（绿点在线/橙点离线）、清空记录、关于（作者 豪 hao）
- 记录本地保存 SharedPreferences（600 条上限），加载时按「发送者+正文+时间」去重

## 构建方式

### A. Android Studio（推荐）
1. 打开 Android Studio → Open → 选 `android/` 目录
2. 等 Gradle 同步完
3. Build → Build Bundle(s)/APK(s) → Build APK(s)
4. 产物：`app/build/outputs/apk/release/app-release.apk`（release 用 debug 签名，可直接安装）

### B. 命令行（需要 JDK 17 + Android SDK）
```sh
cd android
gradle :app:assembleRelease
```

### C. GitHub Actions（无需本地环境，手机上也能拿到 APK）
1. 把 `android/` 整个目录推到 GitHub 仓库（根目录要能看到 `app/`、`settings.gradle`）
2. 仓库 Actions 会自动跑 `.github/workflows/build-apk.yml`
3. 跑完在 Actions 的 Artifacts 下载 `FarChat-apk`，或在 Releases 里下载 `FarChat APK <run号>`
4. 手机上装 APK 时允许「未知来源」

## 安装/使用
1. 装好 APK，打开「远聊」，首次自动生成频道口令
2. 设置 → 连接设置：服务器、频道口令、昵称，双方填同一个口令
3. 状态条显示绿点「在线」后即可互发；对方消息会有通知弹窗
4. 通知没弹：系统设置 → 应用 → 远聊 → 通知，确认「聊天消息」渠道已开启

## 说明
- 本机（iSH/Alpine）的 JVM 跑不起来（内核缺 getcpu 系统调用，OpenJDK 17/11/8 全部初始化失败），所以这台机器上**没能编译出 APK**；本工程代码已通过 javalang 语法解析校验，构建请在 Android Studio / CI 上做。
- 与 iOS 端的协议一致：`POST {server}/{topic}` body `{u,n,t,ts,k}`；`GET {server}/{topic}/json?poll=1&since=<服务器时间>`。
- 后台限制：Android 进程被系统回收后轮询停止，通知随之停止；需要更强的后台保活可以下一步加前台服务。

## 源码
- `app/src/main/java/com/minis/farchat/MainActivity.java`：界面、通知、设置
- `ChatClient.java`：轮询/发送/去重
- `ChatStore.java` / `ChatMessage.java`：本地存储与消息模型
- `scripts/icon.py`：图标生成