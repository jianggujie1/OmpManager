# omp_remote (Flutter MVP)

配合 `omp-bridge` + **Tailscale** 使用的跨平台 Flutter 远程管理端（Android / iOS / Desktop），设计参考了 Google Antigravity Mobile 的 **Live Dashboard + `Needs you` 置顶 + 顶部 Host Switcher** 交互模式。

## 快速运行

```bash
# 1. 拉取依赖
flutter pub get

# 2. 若需补齐原生平台目录（android/ios/macos/windows/linux），在项目根目录执行：
flutter create .

# 3. 运行（确保手机和宿主机已登录同一个 Tailscale 账号）
flutter run
```

## 页面结构

```text
lib/
├── main.dart                         # App 入口与 Riverpod ProviderScope
├── core/
│   ├── theme.dart                    # Material 3 深色“任务指挥台”主题
│   ├── models.dart                   # 协议 v1 数据模型（Host / Session / Entry / Stats）
│   ├── storage/
│   │   └── host_storage.dart         # flutter_secure_storage 安全保存多宿主机与 Token
│   └── network/
│       ├── bridge_api.dart           # Dio REST 客户端（health / pair / sessions / stats）
│       └── bridge_ws.dart            # WebSocket 自动重连（指数退避 + epoch/last_seq 补发）
├── providers/
│   └── bridge_providers.dart         # 多机切换、会话列表、实时事件流与生命周期重连状态
└── features/
    ├── home/
    │   └── dashboard_screen.dart     # 顶部 Host Switcher + Needs you 置顶 + 状态筛选
    ├── thread/
    │   ├── thread_screen.dart        # 流式对话、工具折叠卡片、模型角色切换、Stop 中断
    │   └── approval_sheet.dart       # 单手操作的 Approval / Choice BottomSheet
    ├── hosts/
    │   └── pair_host_screen.dart     # 粘贴配对 JSON 或手动输入 Tailscale URL + 配对码
    └── stats/
        └── stats_screen.dart         # Token 用量、花费与模型分布看板
```

## 后续扩展建议

- **扫码配对**：在 `pair_host_screen.dart` 接入 `mobile_scanner`，直接扫 `omp-bridge pair` 生成的二维码。
- **语音派活**：在 `thread_screen.dart` 输入框旁接入 `speech_to_text`，减少手机打字。
- **Diff 审查抽屉**：在 `omp-bridge` 补齐 `GET /api/sessions/:id/diff` 后，在 `thread_screen.dart` 右上角加语法高亮 Diff 视图。
- **静默通知**：仅针对 `session.input_required` 和 `session.turn_completed` 接入 `ntfy`（可自建在 Tailnet 内）或 FCM。
