# LingXi App

LingXi 的 Android 手机端：配对电脑后远程下发指令，并在手机上查看执行过程。

Flutter 实现，配套服务端由 LingXi 桌面端提供（HTTP + SSE，默认 8088 端口）。

> **仓库状态**：当前只公开了 LICENSE、README 与 .gitignore，Flutter 源码尚未推送。

## 能力范围

- **设备接入**：填写电脑端地址（局域网 / Tailscale / 隧道）与 6 位一次性接入码，把本机公钥登记到后端台账；之后只用本机私钥签名换短期令牌，令牌存平台 keystore。
- **会话列表**：搜索、置顶优先排序、长按置顶或删除、新建会话、明暗主题切换、解除配对。
- **会话内**：SSE 流式渲染（思考块、工具调用、Markdown 增量到达）、审批卡片（PLAN / COMMAND / FILE_WRITE）、选择项卡片、图片与文件附件、草稿同步、下发指令与停止。
- **身份校验**：记住后端 `instanceId` 与指纹，换机或后端换身份时拒绝续期，而不是安静地连到另一台机器。

## 技术栈

| 层 | 选型 |
| --- | --- |
| UI | Flutter（Android），自绘主题与 Markdown 渲染 |
| 网络 | `http` + 手写 SSE 客户端 |
| 存储 | `shared_preferences`（配对信息 / 草稿）、`flutter_secure_storage`（令牌 / 设备私钥） |
| 附件 | `image_picker`、`file_picker`、`mime` |
| 安全 | `cryptography`（设备密钥对与挑战签名） |

## 构建

前置：Flutter SDK（Dart `^3.14`）、Android SDK。

```bash
flutter pub get
flutter run                  # 调试
flutter build apk --release  # 产物在 build/app/outputs/flutter-apk/
```

release 目前沿用 debug 签名，正式分发前请自行配置 `signingConfig`。

## 连接后端

手机端本身不含服务端。桌面端启动服务后，在配对页填写地址与一次性接入码即可；
地址可填局域网 IP、Tailscale 地址或隧道域名，配对页默认值是占位示例，按自己的环境修改。

## 目录结构

```
lib/api/        后端接口、HTTP 与 SSE 客户端、设备身份
lib/services/   应用级服务容器、信任关系（接入 / 令牌续期）
lib/state/      会话与流式消息状态
lib/widgets/    会话 UI 组件（工具调用、审批卡片、Markdown、输入框）
lib/pages/      配对页、会话列表页、聊天页
lib/config/     本地配置存储与迁移
lib/utils/      工具调用展示与差异渲染
test/           单元测试（SSE 解析、续期、工具卡片、配置存储等）
```

## 测试

```bash
flutter test
```

## License

[MIT](LICENSE)
