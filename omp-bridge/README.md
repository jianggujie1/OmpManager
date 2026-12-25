# omp-bridge (MVP)

跨平台（Windows 11 / macOS / Linux）的 `oh-my-pi` (`omp`) 宿主机守护进程，基于 **Bun** 实现（仅 `qrcode-terminal` 一个渲染依赖），配合 **Tailscale Serve** 为 Flutter App 提供符合 `omp-remote-protocol.md` (v1) 的 REST + WebSocket 接口。

## 快速开始

### 1. 启动服务（默认仅监听 `127.0.0.1:8787`）

```bash
bun run start
```

### 2. 通过 Tailscale Serve 暴露到私有网络（自带 HTTPS/WSS 证书）

```bash
tailscale serve --bg --https=443 http://127.0.0.1:8787
```

*(macOS 若未配置 `tailscale` PATH，可使用 `/Applications/Tailscale.app/Contents/MacOS/Tailscale`。)*

### 3. 生成一次性配对二维码

另开一个终端执行：

```bash
bun run pair
```

终端会直接打印二维码（同时也输出 JSON 备用）。用 `omp_remote` App 首页的「扫描二维码」扫描即可完成配对，调用 `POST /api/pair` 换取长期 `device_token`。配对码 10 分钟有效、一次性使用。

### 4. 注册开机自启后台服务

```bash
# Windows 11: 注册计划任务（当前用户登录时启动）
# macOS: 写入 ~/Library/LaunchAgents/com.omp-bridge.plist 并 load
# Linux: 写入 ~/.config/systemd/user/omp-bridge.service 并 enable --now
bun run service:install
```

Linux 上退出 SSH 后仍需保活，请额外执行：

```bash
loginctl enable-linger $USER
```

### 5. 编译单文件可执行程序

```bash
bun run build:win-x64
bun run build:mac-arm64
bun run build:linux-x64
bun run build:linux-arm64
```

## 目录结构

```text
src/
├── cli.ts                   # start / pair / status / devices / service 入口
├── index.ts                 # Bun.serve HTTP + WebSocket 服务器
├── types.ts                 # 协议 v1 类型定义
├── core/
│   ├── auth.ts              # 配对码、设备 Token 存储与吊销
│   ├── event_buffer.ts      # 单调 seq + epoch 环形缓冲（断线补发）
│   ├── model_roles.ts       # 读取 ~/.omp/agent/config.yml 的 modelRoles
│   ├── rpc_manager.ts       # 管理 `omp --mode rpc` 子进程与 NDJSON 映射
│   ├── session_store.ts     # 解析 ~/.omp/agent/sessions/*.jsonl（跳过 256B title 槽位）
│   └── stats_reader.ts      # 只读 ~/.omp/stats.db（含 SQLITE_BUSY 重试退避）
└── platform/
    ├── paths.ts             # 三端路径、omp 与 tailscale 可执行文件探测
    ├── process.ts           # spawn 独立进程组与彻底杀死进程树
    ├── service.ts           # Win11 schtasks / macOS launchd / Linux systemd --user
    └── tailscale.ts         # 自动检测 MagicDNS 与 HTTPS URL
```

## 注意事项

- **模型角色**：`GET /api/config/models` 返回宿主机 `config.yml` 的 `modelRoles`；App 切换角色时发送 WS `session.set_model_role { role }`，bridge 通过 `get_model_picker` / `set_model` 在运行中的 omp 进程上真实切换模型，并把角色写入会话 `model_change` 记录。
- **RPC 字段映射**：`src/core/rpc_manager.ts` 内置了对常见 NDJSON 事件的宽松映射与原始透传（`raw`），接入具体版本 `omp` 时请对照 `can1357/oh-my-pi` 的 `docs/rpc.md` 校准指令与事件字段名。
- **续接分支（continuation）**：桌面端与 bridge 同时操作同一会话时，omp 的 session lease 会把后写入者挪到同目录的新姐妹文件（header 带 `continuationOf`）。`session_store.ts` 会把这些文件折叠为一条会话并按最新轮次选代表分支；`getEntries` / `resume` / `prompt` 自动跟随最新分支，WS 事件仍按客户端请求的 session id 推送。回合结束约 2 秒后 bridge 会关闭该 `omp --mode rpc` 子进程释放 lease，避免后续 resume 再次被迫分叉。
- **统计库表结构**：`src/core/stats_reader.ts` 会自动探测表结构并以 `{ readonly: true }` 打开；如你的 `omp` 版本调整了 `stats.db` 列名，在 `querySummary()` 中微调 SQL 即可。
- **安全边界**：切勿将 `OMP_BRIDGE_HOST` 改成 `0.0.0.0` 直接暴露到公网；始终保持监听 `127.0.0.1` 并通过 Tailscale Serve 接入。
