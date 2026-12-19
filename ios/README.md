# 远聊 FarChat iOS 2.1（iPhone · iOS 16+）

跨网络文本 + 图片/视频聊天，原生 UIKit（Objective-C），作者：**豪 hao**。消息经中转服务器转发，双方无需同一网络。

## 功能
- 频道口令 + 昵称 + 服务器地址（默认 `https://ntfy.sh`，可改自建 relay）
- 3 秒轮询；消息带唯一键 `k`，客户端/本地存储双重去重
- 在线人数：20 秒心跳，45 秒超时，状态条显示「频道 · 在线 · N 人」
- 图片/视频：优先上传自建 relay（`/upload`，25MB），没有 relay 时自动转 `pomf.lain.la` 公共文件站，消息里带外链
- 撤回：长按消息撤回自己的；**管理员权限**（齿轮 → 管理员权限，需密码）可撤回任何人的消息，双方显示「XX 撤回了一条消息」
- 通知：收到他人消息发本地通知（前台横幅 + 声音），齿轮里可跳系统通知设置
- 头像 + 作者署名在「关于远聊」页；聊天记录本地 `Documents/chat.json`（600 条）

## 管理员密码
默认关闭。齿轮 →「管理员权限」→ 输入 `2580` 开启；再输一次关闭。

## 构建
```
sh scripts/build.sh
```
依赖本机 `/var/minis/shared/toolchains`（theos-linux clang-11 + iPhoneOS16.5 SDK + ld + ldid）与 Pillow。
产物：`dist/FarChat-<ver>.ipa`（arm64、ad-hoc 签名，TrollStore 可直接安装）。

## 自建中转（图片/视频必需）
`server/relay.py`，Python3 标准库：

```sh
python3 relay.py --host 0.0.0.0 --port 8080
# 或 nohup python3 relay.py --host 0.0.0.0 --port 8080 > relay.log 2>&1 &
```
App 里服务器填 `http://公网IP:8080`。relay 内存保存：每话题 500 条消息、25MB/文件、12 小时 TTL。

## 协议
- 聊天：`POST {server}/{topic}` body `{"type":"chat","u":设备ID,"n":昵称,"t":正文,"ts":秒,"k":唯一键,"media":{url,type,name,size}}`
- 轮询：`GET {server}/{topic}/json?poll=1&since=<服务器时间戳>`，逐行 JSON
- 在线：`{"type":"presence","u","n","ts"}` 每 20 秒
- 撤回：`{"type":"recall","u","k"}`
- 上传（relay）：`POST {server}/upload?name=&type=`（二进制）→ `{"url":"/file/<id>"}`；`GET /file/<id>`

## 源码结构
- `src/FCService.*`：轮询/发布/心跳/人数/撤回/上传
- `src/FChatViewController.*`：聊天界面、PHPicker、长按撤回、管理员密码
- `src/FChatBubbleCell.*`：气泡 + 图片/视频预览 + 时间
- `src/FChatDateCell.*` / `FChatSystemCell.*`：日期分隔 / 系统消息
- `src/FChatMessage.*` / `src/FChatStore.*`：模型与本地存储
- `src/FCAboutViewController.*`：关于页（头像 + 作者署名）
- `src/FCAppDelegate.*` / `main.m`：入口与通知权限
- `server/relay.py`：ntfy 兼容中转 + 文件上传

## 限制
- 无端到端加密；ntfy.sh 公共话题明文、约 12 小时缓存
- 撤回只标记，服务器缓存原文仍在，到期清除
- iOS 后台被挂起后轮询停止，通知只在 App 存活期间到达
- 公共文件站外链公开；需要隐私请自建 relay