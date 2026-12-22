# Skydive-fix

> 一键修复 ChatGPT 桌面端（Codex 架构）**"Reconnecting… waiting for network / 等待网络"** 假断线，以及 **Skydive 一直转圈** 的问题；并附带一个图形化的一键恢复程序，保证关闭代理后不影响其他软件。

| 项目 | 说明 |
|---|---|
| 适用系统 | Windows 10 / Windows 11（x64） |
| 适用客户端 | ChatGPT 桌面端 / Codex 桌面应用（MSIX 包 `OpenAI.Codex`）与 Codex CLI |
| 安装要求 | **无需安装、无需配置、无需 Python / Node**，双击 `.cmd` 即用 |
| 权限要求 | 管理员权限（运行时自动请求 UAC 提权） |
| 网络要求 | 首次修复时需有一个可连通的代理；恢复程序不需要代理 |
| 可逆性 | 全部改动可一键撤销，绝不触碰登录凭据与对话记录 |
| 协议 | MIT |

---

## 目录

- [快速开始（小白 3 步）](#快速开始小白-3-步)
- [这个仓库里有什么](#这个仓库里有什么)
- [问题背景：为什么明明有网却报"等待网络"](#问题背景为什么明明有网却报等待网络)
  - [假断线是怎么发生的](#假断线是怎么发生的)
  - [三层代理架构](#三层代理架构)
  - [常见的触发场景](#常见的触发场景)
  - [手动自查命令](#手动自查命令)
- [程序一：Skydive-fix.cmd（修复）](#程序一skydive-fixcmd修复)
- [程序二：Skydive-recover.cmd（恢复）](#程序二skydive-recovercmd恢复)
- [参数速查表](#参数速查表)
- [关闭代理后的效果（重点）](#关闭代理后的效果重点)
  - [状态机：managed 与 direct](#状态机managed-与-direct)
  - [如果没装看门狗，影响范围是什么](#如果没装看门狗影响范围是什么)
  - [三种恢复手段对比](#三种恢复手段对比)
- [文件与改动清单](#文件与改动清单)
- [常见问题 FAQ](#常见问题-faq)
- [卸载与手动回退](#卸载与手动回退)
- [技术原理附录](#技术原理附录)
- [开发与贡献](#开发与贡献)
- [License](#license)

---

## 快速开始（小白 3 步）

### 场景 A：ChatGPT 报"等待网络"或 Skydive 一直转圈

1. 打开仓库，下载 [`Skydive-fix.cmd`](Skydive-fix.cmd) 到桌面（**不要解压修改文件名**）。
2. **双击运行**，系统弹出 UAC 提示时点「是」。
3. 等窗口出现 `修复完成` 即可。程序会自动探测系统代理、校验连通性、修复配置、安装看门狗，并重启桌面相关进程（桌面会短暂刷新一下，属正常现象）。

全程不需要输入任何东西——前提是系统代理已经开启且可用。

> 如果系统代理没开，程序会提示你输入代理地址，例如 `http://192.168.1.30:7890`；直接回车留空则保持直连，不会乱改配置。

### 场景 B：关掉代理后，其他软件连不上网了

1. 双击 [`Skydive-recover.cmd`](Skydive-recover.cmd)（同样点「是」提权）。
2. 认真读完窗口里的 10 条注意事项。
3. **点击绿色的「立即恢复（清除代理，回到直连）」按钮**。
4. 看到「恢复成功」提示即完成。

> 注意：直接点窗口右上角的 × 不会执行恢复，程序会弹窗提醒你回去点按钮。这是刻意设计的，避免误以为"打开过就恢复了"。

---

## 这个仓库里有什么

| 文件 | 作用 |
|---|---|
| [`Skydive-fix.cmd`](Skydive-fix.cmd) | 主修复程序：修三层代理、装自动降级看门狗、重启客户端 |
| [`Skydive-recover.cmd`](Skydive-recover.cmd) | 图形化恢复程序：注意事项 + 必须点「立即恢复」的引导式回退 |
| [`README.md`](README.md) | 本文档 |
| [`LICENSE`](LICENSE) | MIT 开源协议 |
| [`.gitattributes`](.gitattributes) | 强制 `.cmd` 以 CRLF 行尾分发，避免 Windows 批处理兼容问题 |

两个 `.cmd` 都是**单文件自包含**的：内部自带 PowerShell 代码，运行时自动提取到临时目录执行并在退出后删除，不依赖任何外部脚本、安装包或第三方库。

---

## 问题背景：为什么明明有网却报"等待网络"

### 假断线是怎么发生的

ChatGPT 桌面端与 Codex CLI 共用 `~/.codex/config.toml` 和 `~/.codex/.env`。当客户端请求的代理地址或模型端点已经失效时，TCP 连接会被**瞬间拒绝或超时**，但客户端的错误归类逻辑比较笼统，最终在界面上只显示「等待网络」「Reconnecting… waiting for network」。

这与真正的断网不同：

| 特征 | 真断网 | 假断线（本补丁解决的问题） |
|---|---|---|
| 浏览器能否打开 `chatgpt.com` | 通常也不能 | **能**，甚至很快 |
| 失败速度 | 超时较慢 | 往往瞬间失败或固定超时 |
| 本机其他软件 | 全部受影响 | 仅特定客户端受影响 |
| 根因 | 链路 / DNS / 网卡 | 配置指向了失效代理或本地端口 |

### 三层代理架构

补丁之所以要同时改三处，是因为 ChatGPT 桌面端体系里**不同组件读取代理的方式完全不同**：

| 层 | 位置 | 谁在读 | 失效后果 |
|---|---|---|---|
| **1. Codex 环境文件** | `~/.codex/.env` 的 `HTTP_PROXY`、`HTTPS_PROXY`、`ALL_PROXY`、`NO_PROXY` | ChatGPT 桌面端主进程、Codex CLI | 报「等待网络」，模型列表超时 |
| **2. 用户级环境变量** | Windows 注册表 `HKCU\Environment` 中的同名变量 | **Skydive 等独立子进程**（由 explorer.exe 拉起，不读 `.codex/.env`） | Skydive 窗口一直转圈，连接全是 `SYN_SENT` |
| **3. WinHTTP 代理** | `netsh winhttp show proxy` | 使用 WinHTTP 栈的 Windows 组件 | 系统级组件联网失败 |

此外还有第 4 个潜在坑：

| 层 | 位置 | 说明 |
|---|---|---|
| **4. 模型端点覆盖** | `~/.codex/config.toml` 的 `openai_base_url` / `base_url` | 被第三方工具改写成 `http://127.0.0.1:11434`（Ollama）或 `127.0.0.1:17841` 等本机端口，本地服务没开时请求瞬间被拒 |

还有 Windows 自己的 **WinINET 系统代理**（`HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings`），浏览器和大部分普通软件读它；本补丁把它当作"代理当前是否开启"的权威信号，并用 `netsh winhttp import proxy source=ie` 把 WinHTTP 与之对齐。

### 常见的触发场景

1. **第三方工具改写 `.env`**：装过 Ollama、本地桥接、模型切换工具后，代理地址被换成虚拟网卡网段（如 `192.168.42.129:7890`），虚拟机关闭后地址失效。本案例就是这种。
2. **代理软件换机器 / 换网段**：代理跑在局域网另一台机器上，换了 Wi-Fi 或 IP 后旧地址不通。
3. **系统代理开了但 WinHTTP 是直连**：Skydive 独立进程拿不到代理，直连外网全部卡在 `SYN_SENT`。
4. **`config.toml` 残留 `openai_base_url`**：指向已关闭的本地模型服务端口。
5. **代理协议 / 节点问题**：SOCKS5 兼容性差、节点处于 DIRECT 模式或节点失效。

### 手动自查命令

在 PowerShell 中逐条运行，可自行确认状态：

```powershell
# 1. 看 .codex/.env 里的代理（应指向当前可用的代理，或为空表示直连）
Get-Content "$env:USERPROFILE\.codex\.env"

# 2. 看 config.toml 是否有指向 127.0.0.1 的模型端点覆盖
Select-String -Path "$env:USERPROFILE\.codex\config.toml" -Pattern 'openai_base_url|base_url'

# 3. 看用户级代理环境变量（Skydive 依赖）
Get-ItemProperty 'HKCU:\Environment' | Select-Object HTTP_PROXY,HTTPS_PROXY,ALL_PROXY,NO_PROXY

# 4. 看 WinHTTP 与 WinINET 系统代理是否一致
netsh winhttp show proxy
Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' | Select-Object ProxyEnable,ProxyServer

# 5. 测试代理端口是否可连（换成你的代理地址）
Test-NetConnection -ComputerName 192.168.1.30 -Port 7890

# 6. 经代理实测 ChatGPT
curl.exe -sS -m 10 -o NUL -w '%{http_code}\n' -x http://192.168.1.30:7890 https://chatgpt.com/

# 7. 看 ChatGPT / Skydive 的真实连接走向（Established 应指向代理）
$ids = (Get-Process ChatGPT,Skydive -ErrorAction SilentlyContinue).Id
Get-NetTCPConnection -State Established -ErrorAction SilentlyContinue |
  Where-Object { $ids -contains $_.OwningProcess } |
  Select-Object OwningProcess,RemoteAddress,RemotePort
```

判断标准：

- 第 6 条返回 `200`（或 `301` / `302`）= 代理链路正常。
- 第 7 条里出现大量 `SynSent` 到陌生公网 IP、没有到代理的连接 = 该进程在直连且连不通，正是 Skydive 转圈的典型特征。

---

## 程序一：Skydive-fix.cmd（修复）

### 完整执行流程

1. **自动提权**：检测是否管理员，不是则通过 `Start-Process -Verb RunAs` 请求 UAC。
2. **确定代理地址**：优先用命令行传入的地址；否则读取 WinINET 系统代理（`ProxyEnable=1` 时的 `ProxyServer`）；再没有则交互式询问，留空即直连。
3. **快速端口探测**：用 `TcpClient` 异步连接，900ms 超时。**不通就直接保持直连并退出，绝不写入死代理**，同时仍会安装看门狗以便代理开启后自动恢复。
4. **修复 `~/.codex/.env`**：首次托管时备份为 `.env.bak-skydive-fix-original`，移除旧的代理四行后写入新的 `HTTP_PROXY`、`HTTPS_PROXY`、`ALL_PROXY`、`NO_PROXY`。
5. **清理 `config.toml`**：若存在指向 `127.0.0.1` / `localhost` 的 `openai_base_url` 或 `base_url`，先备份为 `config.toml.bak-skydive-fix-original`，再在行首加 `#` 注释掉。
6. **同步 WinHTTP**：先 `netsh winhttp import proxy source=ie`；若结果与目标不一致，再执行 `netsh winhttp set proxy` 并附带绕过列表 `localhost;127.*;192.168.*;10.*;<local>`。
7. **写入用户级环境变量**：`HTTP_PROXY` / `HTTPS_PROXY` / `ALL_PROXY` / `NO_PROXY`，让新启动的 Skydive 等独立进程继承。
8. **连通性自检**：调用系统自带 `curl.exe` 经目标代理访问 `https://chatgpt.com/`，打印 HTTP 状态码。
9. **写入状态文件**：`~/.codex/.skydive-fix-state.json`，保存 `proxy`、`mode`、`source`、`updated`。
10. **安装看门狗**：创建当前用户的计划任务 `Skydive-fix-Watch`，每分钟以最高权限静默运行一次 `-WatchOnce`。
11. **重启相关进程**（可 `-NoRestart` 跳过）：结束 Skydive / ChatGPT / explorer，重启 explorer、ChatGPT 主应用与 Skydive。

### 为什么重启 explorer

用户级环境变量的修改不会自动广播给已经运行的进程。explorer.exe 是桌面 shell，重启它后才能把新的环境变量传给随后启动的 Skydive 等子进程。桌面和任务栏会闪一下，已打开的其他窗口一般不会关闭。

---

## 程序二：Skydive-recover.cmd（恢复）

这是一个带图形界面的独立恢复工具，专门给"网络出问题、想立刻退回原状"时使用。

### 界面与交互设计

- 深蓝标题栏 + 醒目提示：「⚠ 请先阅读以下注意事项，再执行恢复」。
- 只读文本框完整列出 **10 条注意事项**：
  1. 适用场景：关闭代理后网络异常、其他软件连不上网时的一键恢复。
  2. 会撤销三层代理：用户级环境变量、WinHTTP 代理、`~/.codex/.env` 代理行。
  3. 恢复后所有软件回到直连；需代理才能访问的网站可能暂时打不开，请重新开启代理软件。
  4. **不会**卸载代理软件，也**不会**改动浏览器自身代理开关。
  5. **不会**删除登录凭据、`auth.json`、对话记录、历史文件或任何个人数据。
  6. 会一并移除自动看门狗，避免代理状态变化后又被自动改回代理模式。
  7. 已打开的 ChatGPT / Codex / Skydive 窗口需要重新打开一次才会加载直连配置。
  8. 恢复后想重新启用修复，双击 `Skydive-fix.cmd` 即可。
  9. 需要管理员权限，点击后会弹 UAC，请点「是」。
  10. 恢复后仍有网络问题，请检查代理软件、路由器或联系网络管理员；本程序只负责撤销补丁的代理改动。
- 红色引导语：「网络有问题？请务必点击下方【立即恢复】完成恢复，不要直接关闭窗口。」
- 绿色大按钮「立即恢复（清除代理，回到直连）」，并设为窗口默认按钮。
- 点击窗口右上角 × 且尚未恢复时，弹出二次确认，**默认焦点在「否」**，把用户引导回「立即恢复」按钮。

### 点击「立即恢复」后执行什么

1. 清除用户级 `HTTP_PROXY` / `HTTPS_PROXY` / `ALL_PROXY` / `NO_PROXY`。
2. `netsh winhttp reset proxy` 重置 WinHTTP 为直连。
3. 移除 `~/.codex/.env` 中由补丁写入的代理行（保留文件里其他内容）。
4. 尝试删除计划任务 `Skydive-fix-Watch`（防止代理变动后又切回代理模式）。
5. 把状态文件的 `mode` 更新为 `direct`。
6. 弹窗逐条显示执行结果，然后关闭窗口。

> 注：状态文件里记录的 `proxy` 会被保留，方便之后重新开启代理时快速恢复；如果不再需要，运行 `Skydive-fix.cmd -Uninstall` 可彻底删除状态文件。

---

## 参数速查表

### Skydive-fix.cmd

| 用法 | 说明 |
|---|---|
| `Skydive-fix.cmd` | 默认：自动探测系统代理、修复、装看门狗、重启客户端 |
| `Skydive-fix.cmd http://192.168.1.30:7890` | 手动指定代理地址（自动补 `http://` 前缀） |
| `Skydive-fix.cmd -NoRestart` | 只修配置，不重启 explorer / ChatGPT / Skydive |
| `Skydive-fix.cmd -NoWatch` | 不安装自动降级看门狗 |
| `Skydive-fix.cmd -Direct` | 立即清除三层代理、回到直连，但**保留看门狗**以便代理开启后自动恢复 |
| `Skydive-fix.cmd -Uninstall` | 完全卸载：移除看门狗、恢复直连、还原 `config.toml`、删状态文件 |
| `Skydive-fix.cmd -WatchOnce` | 内部使用：看门狗单次检测，通常不需要手动运行 |

参数可以组合，例如：

```bat
Skydive-fix.cmd http://192.168.1.30:7890 -NoRestart -NoWatch
```

### Skydive-recover.cmd

| 用法 | 说明 |
|---|---|
| `Skydive-recover.cmd` | 默认：显示注意事项窗口，必须点「立即恢复」 |
| `Skydive-recover.cmd -Silent` | 内部测试用：不弹窗直接执行恢复并打印结果 |

---

## 关闭代理后的效果（重点）

### 状态机：managed 与 direct

安装看门狗后，补丁在状态文件中维护两种模式：

| 模式 | 含义 | 三层配置 |
|---|---|---|
| `managed` | 代理在线，由补丁托管 | `.env` / WinHTTP / 用户环境变量均指向代理 |
| `direct` | 代理关闭，全部恢复直连 | 三层代理全部清除 |

看门狗 `Skydive-fix-Watch` 每分钟静默运行一次 `-WatchOnce`，判断条件为：

```text
代理端口 TCP 可连接  AND  (手动指定代理  OR  WinINET 系统代理已开启)
```

- 判定为**在线**且当前是 `direct` → 调用 `Set-ProxyManaged`，切回代理，写日志「代理恢复，已切回代理模式」。
- 判定为**离线**且当前是 `managed` → 调用 `Set-ProxyDirect`，清除三层代理，写日志「代理已关闭，已自动清除代理并恢复直连」。
- 状态未变化 → 什么都不做（幂等，不频繁改文件，不弹窗，不重启任何进程）。

日志保存在 `~/.codex/.skydive-fix-watch.log`，可随时查看切换记录。

### 如果没装看门狗，影响范围是什么

在以下任一情况，看门狗可能没装上（例如运行环境禁止 `schtasks.exe`、安全软件拦截）：运行 `Skydive-fix.cmd -NoWatch`，或程序提示「看门狗安装失败」。此时关掉代理后，写入的三层代理不会自动清除，影响如下：

| 对象 | 是否受影响 | 原因 |
|---|---|---|
| 新启动的 curl / git / npm / Python requests | ❌ 会连不上网 | 读取用户级 `HTTP_PROXY` / `HTTPS_PROXY` / `ALL_PROXY` |
| 读取代理环境变量的桌面应用 | ❌ 会连不上网 | 同上 |
| 使用 WinHTTP 的 Windows 组件（如系统更新） | ❌ 会连不上网 | WinHTTP 仍指向失效代理 |
| Edge / Chrome 浏览器 | ✅ 一般不受影响 | 读 WinINET 系统代理，代理软件关闭时通常会同步关闭 |
| 本机与局域网地址 | ✅ 不受影响 | 已在 `NO_PROXY` 与 WinHTTP 绕过列表中（`127.*`、`192.168.*`、`10.*`） |

也就是说：**不是全机断网，但会拖累一批程序**。这正是提供恢复程序的原因。

### 三种恢复手段对比

| 手段 | 触发方式 | 是否移除看门狗 | 适用场景 |
|---|---|---|---|
| 看门狗自动降级 | 自动，约 1 分钟内 | 否（代理开了会自动切回） | 最省心，推荐装上看门狗 |
| `Skydive-recover.cmd` | 手动点「立即恢复」 | **是** | 网络出问题、想彻底退回直连且不希望自动切回 |
| `Skydive-fix.cmd -Direct` | 命令行手动 | 否 | 想临时直连，之后代理开了自动恢复 |

---

## 文件与改动清单

### 会被触碰的位置

| 路径 | 改动 | 备份 |
|---|---|---|
| `~/.codex/.env` | 写入/移除 `HTTP_PROXY`、`HTTPS_PROXY`、`ALL_PROXY`、`NO_PROXY` | `.env.bak-skydive-fix-original` |
| `~/.codex/config.toml` | 仅当存在指向 `127.0.0.1` / `localhost` 的 `openai_base_url` 或 `base_url` 时注释掉 | `config.toml.bak-skydive-fix-original` |
| `HKCU\Environment` | 写入/清除 4 个用户级代理环境变量 | 原值通常为空，清除即还原 |
| WinHTTP 代理 | `import proxy source=ie` / `set proxy` / `reset proxy` | 随时可 `netsh winhttp reset proxy` |
| `~/.codex/.skydive-fix-state.json` | 记录 `proxy` / `mode` / `source` / `updated` | 无（纯状态文件，可删） |
| `~/.codex/.skydive-fix-watch.log` | 看门狗状态切换日志 | 无 |
| 计划任务 `Skydive-fix-Watch` | 创建 / 删除 | 无 |

### 明确不会触碰的内容

- `~/.codex/auth.json`（登录凭据）
- 所有 `*.sqlite` 数据库（对话记录、历史、记忆、队列）
- `~/.codex/sessions/`、`~/.codex/logs_2.sqlite`
- 代理软件本身及其配置
- 浏览器代理设置与浏览数据
- Windows 系统文件与注册表其他分支

---

## 常见问题 FAQ

**Q1：双击 `.cmd` 后黑框一闪而过，什么都没发生？**
A：多半是路径含特殊字符被安全软件拦截，或没有管理员权限。请右键文件选择「以管理员身份运行」；如果仍无反应，检查 Windows 安全中心是否把 `.cmd` 加入了执行黑名单。

**Q2：提示「看门狗安装失败」怎么办？**
A：说明当前环境禁止创建计划任务（某些受管环境或安全软件会拦）。修复本身已完成，不影响 ChatGPT / Skydive 恢复。之后关代理时，双击 `Skydive-recover.cmd` 点「立即恢复」即可；也可以运行 `Skydive-fix.cmd -Direct`。

**Q3：为什么恢复之后 ChatGPT 还是转圈？**
A：已经打开的 ChatGPT / Codex / Skydive 进程不会自动继承新的环境变量。请**完全退出并重新打开**这些窗口。如果代理软件本身没开而你需要访问 ChatGPT，请重新开启代理软件，或再运行一次 `Skydive-fix.cmd`。

**Q4：代理地址换了，要不要卸载重装？**
A：不用。直接运行 `Skydive-fix.cmd http://新代理:端口`（或先开启系统代理再直接双击），看门狗的状态文件会自动更新为新地址。

**Q5：我用的是 SOCKS5 代理，能用吗？**
A：本补丁按 `http://` 写入代理地址（HTTP 代理兼容性最好）。有报告指出 Codex 在 Windows 上用 SOCKS5 可能不稳定，建议优先使用 HTTP 代理端口（如 Clash 的 HTTP 混合端口 7890）。

**Q6：代理跑在另一台电脑上，IP 经常变怎么办？**
A：给那台电脑设静态 IP 或 DHCP 保留，然后用 `Skydive-fix.cmd http://固定IP:端口` 运行一次。之后 IP 失效时看门狗会自动降级到直连，不会把网络锁死。

**Q7：公司 / 校园网环境能用吗？**
A：如果网络本身有强制代理且不需要科学上网，通常不需要本补丁；若确实需要自定义代理，请先确认不违反单位网络规定，且 `NO_PROXY` 已覆盖内网域名。

**Q8：如何确认补丁真的生效了？**
A：运行上面「手动自查命令」的第 6、7 条：代理访问 `chatgpt.com` 返回 200，且 ChatGPT / Skydive 的 `Established` 连接指向代理地址。

**Q9：恢复程序点「立即恢复」后，看门狗还会把代理切回去吗？**
A：不会。恢复程序会一并删除计划任务 `Skydive-fix-Watch`，所以是彻底回到直连。想重新启用自动托管，再双击 `Skydive-fix.cmd`。

**Q10：会不会把我的聊天记录弄丢？**
A：不会。补丁只处理代理相关配置和状态文件，不碰任何数据库、会话文件或凭据文件。

---

## 卸载与手动回退

### 推荐：一键卸载

```bat
Skydive-fix.cmd -Uninstall
```

执行内容：删除计划任务 `Skydive-fix-Watch` → 清除用户级代理环境变量 → `netsh winhttp reset proxy` → 移除 `~/.codex/.env` 代理行 → 从备份还原 `config.toml` → 删除状态文件。之后重启 ChatGPT / Skydive。

### 手动回退命令

如果想自己逐条清理：

```powershell
# 1. 清除用户级代理环境变量
foreach ($n in @('HTTP_PROXY','HTTPS_PROXY','ALL_PROXY','NO_PROXY')) {
    [Environment]::SetEnvironmentVariable($n, $null, 'User')
}

# 2. 重置 WinHTTP
netsh winhttp reset proxy

# 3. 清理 .codex/.env 中的代理行
$envFile = "$env:USERPROFILE\.codex\.env"
if (Test-Path $envFile) {
    (Get-Content $envFile -Encoding UTF8 |
      Where-Object { $_ -notmatch '^\s*(HTTP_PROXY|HTTPS_PROXY|ALL_PROXY|NO_PROXY)\s*=' }) |
      Set-Content $envFile -Encoding UTF8
}

# 4. 删除看门狗计划任务（需管理员）
schtasks /Delete /TN 'Skydive-fix-Watch' /F

# 5. 删除状态与日志文件（可选）
Remove-Item "$env:USERPROFILE\.codex\.skydive-fix-state.json" -ErrorAction SilentlyContinue
Remove-Item "$env:USERPROFILE\.codex\.skydive-fix-watch.log" -ErrorAction SilentlyContinue
```

---

## 技术原理附录

### WinINET vs WinHTTP vs 环境变量

| 机制 | 典型使用者 | 谁设置它 |
|---|---|---|
| WinINET | Edge、Chrome、Internet Explorer、大量普通应用 | 代理软件写入注册表 `ProxyEnable` / `ProxyServer` |
| WinHTTP | Windows 更新、系统服务、部分原生程序 | `netsh winhttp`，默认**不自动跟随 WinINET** |
| 环境变量 | curl、git、npm、Python、Electron / Rust 应用 | 用户级/系统级环境变量，或应用私有的 `.env` |

这就是本案例的关键：ChatGPT 桌面端读 `~/.codex/.env`，Skydive 独立进程读用户级环境变量，而 WinHTTP 默认还是「直接访问」。三层不一致时，只修其中一层必然顾此失彼。

### 为什么 Skydive 特别容易转圈

Skydive 是 MSIX 包内以 `Skydive.exe --desktop-pipe <id>` 启动的独立进程。它既不读 `~/.codex/.env`，也不继承 ChatGPT 主进程的内存环境，而是从 explorer.exe 继承用户级环境变量。如果拿不到代理，它会直接向境外域名发起 TCP 握手，在受限网络下表现为大量 `SynSent` 状态、永不建立连接，界面就一直转圈。

### 为什么要管理员权限

`netsh winhttp` 修改的是系统级 WinHTTP 配置，`schtasks /Create /RL HIGHEST` 创建最高权限计划任务，都需要管理员令牌。因此两个程序启动时都会自动请求 UAC 提权。

### 单文件 `.cmd` 的实现方式

`.cmd` 文件末尾以 `#POWERSHELL_BEGIN#` 为分隔线，头部一行 PowerShell 命令读取自身文件内容、提取分隔线之后的 PowerShell 代码、以 UTF-8 BOM 写入 `%TEMP%` 下的随机临时 `.ps1`，用 `-ExecutionPolicy Bypass` 执行后在 `finally` 中删除。这样：
- 用户只需双击一个文件，不用管执行策略；
- 中文在 Windows PowerShell 5.1 下不会乱码；
- `.gitattributes` 保证下载归档时 `.cmd` 使用 CRLF 行尾，避免批处理解析异常。

---

## 开发与贡献

本地目录结构：

```text
Skydive-fix/
├── Skydive-fix.cmd      主修复程序（cmd 头 + 内嵌 PowerShell）
├── Skydive-recover.cmd  图形化恢复程序（WinForms）
├── README.md            本文档
├── LICENSE              MIT
└── .gitattributes       CRLF 行尾约束
```

无构建步骤，直接编辑 `.cmd` 即可。测试建议：

```bat
:: 只测配置修复、不重启应用、不装看门狗
Skydive-fix.cmd -NoRestart -NoWatch

:: 测恢复程序（会清除三层代理，测完重新运行上面的修复命令）
Skydive-recover.cmd -Silent
```

欢迎提交 Issue 反馈新的触发场景或误判情况，也欢迎 PR。

---

## License

[MIT](LICENSE) © 2026 ShirakawaFM
