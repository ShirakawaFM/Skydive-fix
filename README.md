# Skydive-fix

一键修复 ChatGPT 桌面端（Codex 架构）出现的 **"Reconnecting… waiting for network / 等待网络"** 假断线，以及 **Skydive 一直转圈** 的问题。

适用于 Windows 10 / 11，无需安装、无需配置，双击即用。**关闭代理后会自动恢复直连，不会拖累其他软件。**

---

## 症状

- 代理明明开着，ChatGPT 桌面端却一直提示「等待网络」「Reconnecting… waiting for network」。
- 对话能发但模型列表加载失败，或 Skydive 窗口永远转圈。
- 浏览器打开 `chatgpt.com` 正常，客户端却连不上。

## 根因

这类报错通常**不是真的断网**，而是客户端或它的独立组件连接到了失效的代理 / 端点，请求被瞬间拒绝，界面只笼统地报「等待网络」。常见有三层：

| 层 | 配置文件 / 设置 | 谁在用 |
|---|---|---|
| 1 | `~/.codex/.env` 的 `HTTP_PROXY` / `HTTPS_PROXY` / `ALL_PROXY` | ChatGPT 桌面端、Codex CLI |
| 2 | Windows 用户级环境变量 `HTTP_PROXY` / `HTTPS_PROXY` / `ALL_PROXY` | Skydive 等独立子进程 |
| 3 | WinHTTP 代理（`netsh winhttp show proxy`） | 使用 WinHTTP 的 Windows 组件 |

另外，部分第三方工具会改写 `~/.codex/config.toml` 里的 `openai_base_url` 指向 `127.0.0.1:11434` 等本机端口；本补丁也会检查并清理该类残留。

只要其中一层指向了失效地址（例如虚拟网卡网段 `192.168.42.129:7890`），就会出现上述假断线。

## 用法

### 最简单：双击运行

1. 下载 [`Skydive-fix.cmd`](Skydive-fix.cmd) 到桌面或任意目录。
2. **双击运行**（会自动请求管理员权限）。
3. 补丁自动读取系统代理、校验连通性、修复三层配置、安装看门狗，然后重启 explorer、ChatGPT 和 Skydive。

全程无需输入任何东西（前提是系统代理已配置且可用）。

### 参数

| 参数 | 作用 |
|---|---|
| `Skydive-fix.cmd http://IP:端口` | 手动指定代理地址 |
| `Skydive-fix.cmd -NoRestart` | 只修配置，不重启应用与桌面 |
| `Skydive-fix.cmd -NoWatch` | 不安装自动降级看门狗 |
| `Skydive-fix.cmd -Direct` | 立即切回直连（清除全部补丁代理设置） |
| `Skydive-fix.cmd -Uninstall` | 完全卸载：移除看门狗、恢复直连、还原 `config.toml` |

### 网络出问题？一键恢复程序

另外提供了一个独立的图形化恢复程序 [`Skydive-recover.cmd`](Skydive-recover.cmd)：

1. 双击运行（自动请求管理员权限）。
2. 窗口会先列出 **10 条注意事项**，说明会改什么、不会影响什么、哪些窗口需要重开。
3. **必须点击绿色的「立即恢复（清除代理，回到直连）」按钮**才会执行；直接点右上角关闭会被拦截并二次提醒，避免误以为已经恢复。
4. 点击后自动清除三层代理、移除看门狗，并弹出结果清单。

适合「关了代理之后其他软件连不上网」「网络异常想立刻退回原状」的场景，不想装看门狗的人也可以只留这个恢复程序备用。

### 关闭代理后的效果（重点）

补丁默认会安装一个名为 `Skydive-fix-Watch` 的当前用户计划任务，**每分钟静默检测一次代理状态**：

- **代理软件关闭 / 系统代理关闭 / 代理端口不通** → 自动清除用户级代理环境变量、重置 WinHTTP 为直连、移除 `~/.codex/.env` 中的代理行。此时系统、浏览器和其他所有软件都回到正常直连状态，**不会残留死代理把网络锁死**。
- **代理重新开启** → 自动重新写入三层代理配置，ChatGPT 与 Skydive 恢复可用。
- 状态切换会记录到 `~/.codex/.skydive-fix-watch.log`。

另外，**首次运行时代理没开也不会搞坏网络**：补丁检测到端口不通会直接保持直连，绝不写入失效地址。

> 提示：如果关闭代理时 Skydive 窗口已经打开并卡住，重新打开一次 Skydive 即可（已运行的进程不会自动继承新的环境变量；ChatGPT 主窗口与浏览器不受影响）。

## 补丁做了什么

1. 自动探测系统代理（也可手动传入），先用 TCP 快速探测端口；**不通则保持直连，不写入任何代理**。
2. 备份 `~/.codex/.env` 为 `.env.bak-skydive-fix-original`，更新其中三个代理地址与 `NO_PROXY`。
3. 检查 `~/.codex/config.toml` 中是否残留指向 `127.0.0.1` 的 `openai_base_url`，发现则备份并注释掉。
4. `netsh winhttp import proxy source=ie` 同步 WinHTTP 代理，使其与系统代理一致。
5. 写入用户级 `HTTP_PROXY` / `HTTPS_PROXY` / `ALL_PROXY` / `NO_PROXY` 环境变量，让 Skydive 这类独立进程继承。
6. 用系统自带 `curl.exe` 实测 `chatgpt.com` 连通性。
7. 安装 `Skydive-fix-Watch` 看门狗，实现代理关闭自动降级、开启自动恢复。
8. 重启 explorer.exe、ChatGPT 与 Skydive，使配置生效。

## 注意

- 如果以后**更换代理地址**，重新运行一次本补丁即可（看门狗会跟随状态文件里的新地址）。
- 补丁只改代理相关配置，不会触碰登录凭据、对话记录或 `auth.json`。
- 完全不想保留看门狗时运行 `Skydive-fix.cmd -Uninstall`。

## License

MIT
