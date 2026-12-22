# Skydive-fix

一键修复 ChatGPT 桌面端（Codex 架构）出现的 **"Reconnecting… waiting for network / 等待网络"** 假断线，以及 **Skydive 一直转圈** 的问题。

适用于 Windows 10 / 11，无需安装、无需配置，双击即用。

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
3. 补丁会自动读取 Windows 系统代理，校验连通性，修复全部三层配置，然后重启 explorer、ChatGPT 和 Skydive。

全程无需输入任何东西（前提是系统代理已配置且可用）。

### 指定代理地址

如果系统代理未开启，或想手动指定：

```bat
Skydive-fix.cmd http://192.168.1.30:7890
```

### 只修复、不重启

```bat
Skydive-fix.cmd -NoRestart
```

### 回退 / 卸载

```bat
Skydive-fix.cmd -Uninstall
```

会清除用户级代理环境变量、重置 WinHTTP 代理为直连，并从时间戳备份恢复 `~/.codex/.env`。

## 补丁做了什么

1. 自动探测系统代理（也可手动传入），先测试代理端口是否可连，不通则直接报错退出。
2. 备份 `~/.codex/.env` 为 `.env.bak-skydive-fix-<时间戳>`，再更新其中三个代理地址与 `NO_PROXY`。
3. 检查 `~/.codex/config.toml` 中是否残留指向 `127.0.0.1` 的 `openai_base_url`，发现则自动注释掉（同样先备份）。
4. `netsh winhttp import proxy source=ie` 同步 WinHTTP 代理，使其与系统代理一致。
5. 写入用户级 `HTTP_PROXY` / `HTTPS_PROXY` / `ALL_PROXY` / `NO_PROXY` 环境变量，让 Skydive 这类独立进程继承。
6. 用系统自带 `curl.exe` 实测 `chatgpt.com` 连通性。
7. 重启 explorer.exe、ChatGPT 与 Skydive，使配置生效。

## 注意

- 如果以后更换代理地址，需要重新运行一次本补丁，或同步修改上述三处。
- 所有改动都有备份，可随时用 `-Uninstall` 回退。
- 补丁只改代理相关配置，不会触碰登录凭据、对话记录或 `auth.json`。

## License

MIT
