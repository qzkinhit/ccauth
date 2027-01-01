# ccauth

简体中文 | [English](README.en.md)

面向 AI 编程与科研工作流的中转站账号统一管理、模型真实可用性检测、多站故障转移分流、六角色多模型协作、科研去 AI 腔写作规则注入与调用监控工作台，同时完整支持 Claude Code、Antigravity（反重力）、Codex 与 Gemini CLI 的官方多账号免重新登录切换。

提供原生 macOS 桌面应用（Apple Silicon 与 Intel 通用包）、Windows 桌面客户端以及零第三方依赖的单文件 Python 命令行工具。

![中转站管理与签到](docs/screenshots/stations.png)

## 解决什么问题

重度使用 Claude Code、Antigravity 与 Codex 时，日常工作流通常会同时接入多个官方账号与一批公益站或第三方中转站（NewAPI、OneAPI、Sub2API 等）。实际使用中往往会遇到以下痛点：

1. **列表有模型不等于真能用**：许多中转站的 `/v1/models` 列出了 `gpt-6.2-sol`、`gpt-6.2-astra` 或 `gemini-4-neon`，实际调用却返回“无可用渠道”“上游负载饱和”或只开放了特定原生接口，反重力与 Codex 列表里塞满失效站点后极难维护。
2. **多站点签到、查余额与防封号巡检琐碎**：不同公益站分属站内按钮签到、登录即签到、阿里云滑块/JS 浏览器校验签到、Sub2API 签到等不同机制，且频繁用脚本发 `ping` 极易触发风控封号。
3. **单一客户端难以跨渠道分流与故障转移**：Codex 默认把主代理与全部子代理发往同一上游；反重力桌面版默认不支持直接填入第三方 API Key 或按“工具步骤 / 写作步骤”拆分模型省费。
4. **多模型科研与工程协同缺少闭环调度**：需要主决策模型把控核心代码与论文正文，同时让擅长创意审读的 Gemini、擅长批量跑数执行的 Codex `sol`、擅长严苛挑刺审查数学证明的 `astra` 以及可编辑学术插图流水线各司其职。

`ccauth` 将上述链路收拢进一套本地状态库（`~/.ccauth`，权限 `700`/`600`）与七个可视化工作栏，界面上的每一次点击均直接驱动底层 `ccauth` 命令，图形端与命令行状态完全同源。

---

## 七栏工作台总览

### 1. 中转站管理与签到（统一账号池与真实模型检测）

所有第三方中转站与公益站在第五栏集中维护，遵循“一账号对应一 Key”设计：

- **余额最后一次有效值持久化**：实时拉取各站剩余额度与累计已用额度；即使某站临时断连或 TLS 握手失败，界面也会保留上一次查询到的有效余额并标注刷新状态，不会丢失账面记录。
- **五种签到模式与定时巡检**：支持仅 API Key、NewAPI 站内按钮签到、老版登录即签到、无头 Chrome 过盾签到与 Sub2API 签到，可由系统定时任务每天自动完成签到与每日一次巡检。
- **LeetCode Hot 100 编程题实测与防封号保护**：拒绝容易触发风控的空白 `ping`，改用 Hot 100 经典算法题测试模型真实代码生成能力；内置每日 1 至 2 次防封号频控提示，支持多选勾选批量检测，且单点某站「测模型」时其余站点按钮绝不置灰，可随时继续点击加入检测队列。

### 2. Codex 管理（官方账号 + 纯第三方中转直连 + 多级分流路由）

![Codex 管理与多级故障转移分流](docs/screenshots/codex.png)

- **三种运行模式无缝切换（官方 / 纯中转直连 / 多站分流）**：
  - **官方 OpenAI 账号直连**：保存多份 OpenAI OAuth 登录态一键切换，切往第三方时自动备份原官方登录态，切回时自动恢复。
  - **纯第三方中转站直连（类似 CC Switch，不开分流）**：不启动本地代理，直接按 Codex 标准格式写入 `~/.codex/config.toml` 与 `auth.json`（含 `OPENAI_API_KEY`、`base_url`、`requires_openai_auth = true` 与 `supports_websockets = false`），并支持随时一键更换当前直连模型。
  - **多站分流与故障转移（按需开启）**：开启本地分流服务（`127.0.0.1:18766`，同时支持 macOS 与 Windows），支持主/子代理拆分模型、会话黏性负载均衡与遇 429/503 自动故障转移。
- **一键同步可用站点与模型**：点击「一键同步可用站点与模型」，自动从签到栏最新实测记录中提取真实能跑 `gpt-6.1-sol`、`gpt-6.2-sol`、`gpt-6-astra`、`gpt-6.2-astra` 的站点生成多级故障转移路由，并将失效站点从本栏移除（原账号与 Key 仍保留在签到栏）。
- **会话黏性负载均衡与子代理强度接管**：同一级配置多个站点时按会话 ID 哈希分配（兼顾负载均衡与中转站 Prompt Cache 命中），单站遇 429/503 自动切换同级或下一级候选站；可独立指定派出的子代理模型与 `reasoning.effort` 思考强度（如 `max`）。
- **一键测官方账号的模型指纹**：每个已保存的官方账号旁都有「测指纹」按钮，可选模型、思考强度与是否 fast。测试通过官方 `codex` 程序提 3 道题，再与开源指纹库 [Dubias](https://github.com/Ikaleio/dubias) 比对，给出最像的模型与概率。测试时不切换账号，只在手动点击时进行，会用掉少量额度。保存的登录过期时会先询问，确认后由 Codex 更新并存回该账号。

![官方账号的模型指纹](docs/screenshots/fingerprint.png)

### 3. 反重力 Antigravity（官方账号 + 本地桥接与省调用路由）

![反重力官方与第三方中转管理](docs/screenshots/agy.png)

- **Google 官方多账号与第三方中转隔离切换**：保存多份 Antigravity 官方 Google 登录态；切至第三方中转时，本地桥（`127.0.0.1:18765`）接管生成请求并隔离 Google OAuth 令牌、项目号与 `installation_id`，绝不向第三方站点泄露官方身份。
- **一键测官方账号的模型指纹**：与 Codex 页相同，可选模型与思考强度，不切换账号，不读取也不改动钥匙串。Windows 上测试当前登录的账号。
- **一键同步可用 Gemini 站点**：自动同步实测支持原生 `/v1beta/` 或兼容接口的 Gemini 模型（如 `gemini-4-neon1`、`gemini-4-neon`、`gemini-4-carbon`），自动清理当前无可用 Gemini 渠道的失效站点。
- **按轮次分流省调用**：支持为工具返回步骤（`cheap`）与长文撰写步骤（`writer`）分别指定模型，并可附加合并工具调用的省费提示词（`hint`）与多 Key 额度耗尽自动切换（`fallback`）。

### 4. 六角色多模型协作模式（支持直连反重力官方 Google 账号）

![六角色多模型协作模式](docs/screenshots/collab.png)

- **主决策模型三选一**：支持指定 Claude（默认）、反重力 Antigravity 或 Codex 作为主决策模型，统管核心路线、核心算法代码与论文正文执笔。
- **直接选用反重力官方 Google 账号**：Gemini 创意与审读侧不仅支持已配置的公益站，还可直接选择「反重力官方 Google 账号（当前登录或任意已保存官方账号）」。即使第一栏反重力当前切在第三方中转模式，协作代理也能独立走官方通道调用 `gemini-4-neon-high` / `gemini-4-neon-xhigh` / `gemini-4-carbon-high`，零第三方额度消耗。
- **模型下拉框实时联动实测状态**：所有角色的候选模型列表均根据第一栏反重力与第二栏 Codex 的配置及实测可用性动态生成，并在下拉项旁直接标注可用站点。

### 5. 科研与技术写作规则（默认开启提示词注入 + research-builder 开源词库自动提取）

![科研与技术写作规则及术语规范](docs/screenshots/writing.png)

- **内置三大核心写作总则（默认开启，可随时关闭）**：开启后以独立起止锚点（`<!-- ccauth writing: begin -->`）自动写入 Claude Code（`~/.claude/CLAUDE.md`）、反重力（`~/.gemini/config/GEMINI.md`）与 Codex（`~/.codex/AGENTS.md`），并在协作模式调用写作审读时同步生效：
  1. **去矫饰文风与标点句式硬禁令（Remove all mannered prose）**：科学严谨，正文严禁破折号与分号句式，不滥用冒号解释与括号夹注，禁用修辞性短句、凑三项排比、「不是 A 而是 B」式膨胀对照与拟人化表达。
  2. **格赖斯合作原则与四项会话准则**：确保信息充分不冗余、论述真实有依据、回应紧扣问题、表达清晰有序，彻底杜绝 AI 口吻、元话术铺垫与“谜语人”式悬念卖关子。
  3. **面向大同行的自前向后线性可读性**：假定审稿人是大同行，首次出现即给清晰定义，图注与表注必须自足，最大限度减少读者不断往后翻找定义的情况。
- **中英文科研禁用词红线与术语规范对照表**：内置“红线、闭环、抓手、赋能、值得注意的是、delve、tapestry、pivotal、silver bullet”等中英双语禁用词，以及“污染 / 噪声 → 数据错误（data error）”“拒绝约束 → 否定约束（Denial Constraint, DC）”“稳健 → 鲁棒”等科研术语规范，支持界面与命令行随时插入自定义违禁词和术语映射，并支持一键扫描 `.tex` / `.md` / `.docx` / `.pptx` 文稿。
- **与开源科研体系 [research-builder](https://github.com/qzkinhit/research-builder) 一键联动**：本模块的核心去 AI 腔红线与用词规范源自作者开源的科研辅助技能库 **[research-builder](https://github.com/qzkinhit/research-builder)**（涵盖实证论文五阶段构建、方向选题证伪筛题与定理精修、改编自 humanizer 的 32 条学术去 AI 腔手册、双语排版审计工具集，配套桌面双语 LaTeX 编辑器 **[BiWrite](https://github.com/zzccppp/biwrite)**）。界面与命令行（`ccauth writing sync-rb`）支持直接从 `https://github.com/qzkinhit/research-builder` 自动提取并合并最新词库。

### 6. 统一调用日志监控（严格排除 Claude 官方账号）

![统一调用日志监控](docs/screenshots/calllog.png)

- **三路日志统一观测**：汇总反重力本地桥、Codex 本地分流器以及协作模式子代理的全部调用记录，直观展示请求模型到实际模型的映射、多站故障转移尝试链、首字耗时、总耗时、输入输出 Token、提问内容与回复摘要。
- **严守安全红线**：`ccauth` 绝不代理、拦截或监控任何 Claude Code 官方账号流量，彻底规避官方账号风控隐患。

### 7. 配置一键导出与导入

窗口右上角工具栏与命令行均提供配置导入导出功能。导出时可勾选是否包含中转站 API Key（分享给朋友用同一批公益站时勾选，公开分享路由与协作模板时可取消勾选一键脱敏），默认不导出个人官方 OAuth 登录态与站点签到密码。

### 与 BiWrite 联动：一键导入写作接口

[BiWrite](https://github.com/zzccppp/biwrite) 是开源的双语论文编辑器，支持 macOS 与 Windows，翻译与写作助手使用用户自己的模型接口。在 BiWrite 的设置中点「从 ccauth 导入」，即可读取本机 `ccauth` 保存的站点、API Key 与模型检测结果。

- 列表按 `ccauth` 最近一次检测的结果排列，可用的模型排在前面并已勾选，其余折叠在下方，可以手动勾选。不支持 BiWrite 的站点不会导入。
- 导入时不向任何站点发送请求，BiWrite 也不会自动测活。需要检测时在 `ccauth` 中进行，或在 BiWrite 中点「测试」。
- 同一站点的多个 Key 合并为一个号池，BiWrite 中已有的接口保持不变。
- 两个程序都在本机读写，Key 不经过其他服务器。

桌面版窗口右上角的「导入到 BiWrite」按钮会打开 BiWrite，未安装时打开下载页。

---

## 下载与安装

### 桌面客户端下载

前往 [GitHub Releases](https://github.com/qzkinhit/ccauth/releases/latest) 下载对应系统的编译包：

- **macOS（macOS 14+，Apple Silicon 与 Intel 通用）**：下载 `ccauth-macos-universal.zip`，解压后将 `ccauth.app` 拖入 `/Applications`（应用程序）即可运行。支持全屏自适应字号与 `⌘+` / `⌘-` / `⌘0` 全局缩放。点击窗口左上角关闭按钮（`×` 或 `⌘W`）时自动后台驻留收纳，若本机已安装 [CleanQuit](https://github.com/qzkinhit/CleanQuit) 则直接合并收纳至 CleanQuit 菜单栏图标内部，不额外占用菜单栏空间，未安装 CleanQuit 时自动在顶部菜单栏显示独立图标。
- **Windows（64 位免安装）**：下载 `ccauth-windows-x64.zip`，解压后保持 `ccauth-gui.exe` 与 `ccauth.exe` 在同一文件夹内，双击 `ccauth-gui.exe` 即可打开七栏图形界面。

### 命令行一键安装（macOS / Linux）

```sh
curl -fsSL https://raw.githubusercontent.com/qzkinhit/ccauth/main/install.sh | sh
```

或手动下载单文件脚本（仅依赖 Python 3.8+ 标准库，不引入任何第三方 pip 依赖）：

```sh
curl -fsSL https://raw.githubusercontent.com/qzkinhit/ccauth/main/ccauth -o ~/.local/bin/ccauth
chmod +x ~/.local/bin/ccauth
export PATH="$HOME/.local/bin:$PATH"
```

### 从源码编译 macOS 应用

```sh
cd mac
./build.sh            # 生成 mac/build/ccauth.app（arm64 + x86_64 通用二进制）
./build.sh --install  # 编译并安装到 /Applications/ccauth.app
```

---

## 协作模式的底层工作原理

很多用户好奇：开启协作模式后，主决策模型是怎么知道何时以及如何调度其他模型的？是每次聊天由外层包装脚本发提示词吗？

不是外层包装，也不需要改变你平时启动 `claude`、`agy`（或 Antigravity 桌面版）与 `codex` 的方式。它的完整工作闭环由三层机制组成：

1. **全局规则文件的起止锚点注入**
   当执行 `ccauth collab on` 或在界面切换主决策模型与角色模型时，`ccauth` 会在对应客户端启动会话必读的全局长期指令文件末尾，写入一段用 `<!-- ccauth collab: begin -->` 与 `<!-- ccauth collab: end -->` 包裹的协作规范：
   - 主决策选 **Claude** 时：主决策规范写入 `~/.claude/CLAUDE.md`，执行配合规范写入 `~/.codex/AGENTS.md`。
   - 主决策选 **反重力 Antigravity** 时：主决策规范写入 `~/.gemini/config/GEMINI.md`（并自动维护 `~/.gemini/GEMINI.md` 软链接），执行配合规范写入 `~/.codex/AGENTS.md`。
   - 主决策选 **Codex** 时：主决策与子代理配合规范合并写入 `~/.codex/AGENTS.md`。
   关闭协作模式（`ccauth collab off`）时，只精准剥离锚点之间的段落，你原有的个人规则分毫不动。

2. **主决策模型通过自身 Bash 工具按需调用 `ccauth collab` 子命令**
   注入的规范段落里写明了六个角色的权责边界，并嵌入了当前已选定的模型名与标准命令行接口。Claude Code、Antigravity 与 Codex 本身都具备执行本地 Shell 命令的能力，因此在推进项目遇到对应环节时，主决策模型会主动运行本机的 `ccauth collab ...` 命令把文件发给专项代理，读取输出文件后再自行核验裁决：
   - **主决策模型（你正在对话的主 Agent）**：亲自负责路线决策、关键算法核心代码编写与论文正文执笔，绝不把全文写作或最终拍板权外包给子代理。
   - **写作审核代理（`ccauth collab review` / `explain`）**：将整篇稿件或中英双语稿打包为**单次请求**发给 Gemini（如 `neon`），只返回 Markdown 逐条审读意见或工程汇报白话摘要，不直接改文件，交由主决策模型逐条核实改稿。
   - **Idea 代理（`ccauth collab ideas [--search]`）**：在科研指标遇到瓶颈时构思 5 至 8 条可证伪的候选突破方案（可开启联网文献检索），供主决策模型取舍。
   - **执行与监督代理（`ccauth collab exec` / `audit`）**：拉起本地无交互 `codex exec`（或走 Codex Responses 接口，默认 `sol`）在工作目录编写实验脚本、批量搜参跑数或做代码与 CSV 核对；主决策模型收到汇报后必须亲自查 `git diff` 与原始结果文件核验。
   - **防御性/理论审核代理（`ccauth collab defend`）**：调用高度谨慎挑剔的推理模型（默认 `astra`）专门排查定理假设遗漏、数学证明漏洞、边界反例与评测数据泄漏；规范明确指示主决策模型**仅提取确凿的数学与逻辑硬伤加以修正，过滤掉过度保守的免责限定词**，避免前沿科研论断无故退缩。
   - **三段式画图代理（`ccauth collab draw`）**：由 `ccauth` 在本地自动串联三步闭环：第 1 步调 Gemini（`neon`）输出版式规范与矢量/高清视觉初稿；第 2 步调 Codex（`sol`）看图临摹写出原生可编辑的 `python-pptx` 或分层 SVG 生成脚本，并在本地调用 LibreOffice 与 `pdftoppm` 渲染出实际预览图；第 3 步把初稿图、渲染预览图与生成脚本一并送回 Gemini（`neon`）做多模态双图对比，修正文字贴边、框线不齐或箭头偏移，输出最终可编辑的 `.pptx` / `.svg` 与高清预览图。

3. **底层密钥隔离、故障转移与额度保护全托管**
   主决策模型在调用上述命令时完全接触不到任何 API Key 或中转站地址。`ccauth` 在底层自动优先选取实测可用的站点（或通过干净环境直接调用反重力官方 Google 账号），遇到单站限流或报错自动切往下一候选渠道，守住至少一个 Key 的余额安全保留线（默认 \$30），并将每次调用耗时与 Token 写入第四栏「调用日志」。

---

## 命令行速查

### 1. 中转站统一管理、查余额与每日签到

```sh
# 新增或更新中转站（mode 可选 none | newapi | login | browser | sub2api）
ccauth station save sub2-plus --url https://sub2-plus.example.net --key sk-xxxx --mode none
ccauth station save any-daily --url https://anyrouter.example.org --key sk-yyyy --mode browser --user alice

# 弹出独立 Chrome 登录一次保存会话（适用于 LinuxDO 等第三方授权过盾签到站点）
ccauth station browser-login any-daily

# 列出所有中转站 / 单独或全部刷新余额（结果持久化保存）
ccauth station list
ccauth station balance
ccauth station balance sub2-plus

# 识别消息里的兑换码与站点，先预览再兑换
ccauth redeem --dry-run "兑换码：xxxxxxxx 登录 sub2-plus.example.net"
ccauth redeem --clipboard

# 关闭或恢复某个站点的测活与协作单次调用
ccauth probe --off sub2-plus
ccauth probe --on sub2-plus

# 立即执行全站或单站签到 / 安装系统定时任务（每日自动签到并默认每日一次巡检）
ccauth agy checkin
ccauth agy checkin any-daily
ccauth agy checkin --install
ccauth agy checkin --uninstall
```

### 2. 模型真实可用性检测（Hot 100 编程题 + 防封号频控）

```sh
# 实测全部已配置 API Key 的中转站（先查 /v1/models，再用 Hot 100 编程题验证真实代码生成）
ccauth probe

# 多选指定站点批量实测（支持逗号分隔或空格分隔多个站点）
ccauth probe agentrouter-main,sub2api-plus
ccauth probe agentrouter-main sub2api-plus --force   # --force 可突破单站每日 2 次防封号保护上限

# 自定义或恢复默认常用检测模型匹配族
ccauth probe --set-models gpt-6.1-sol,gpt-6.2-sol,gpt-6-astra,gpt-6.2-astra,gemini-4-neon,gemini-4-carbon
ccauth probe --reset-models
```

### 3. 反重力（Antigravity）与 Codex 一键同步及分流

```sh
# 按最新实测结果一键同步可用站点与模型，并从该栏自动清理失效站点（原 Key 仍保留在中转站管理中）
ccauth agy sync-available
ccauth codex sync-available

# 反重力：官方 Google 账号与第三方中转切换（中转模型自动注入下拉列表并带 [站点名] 标记）
ccauth agy save work                                 # 保存当前官方 Google 登录态为 work
ccauth agy use official work                         # 切回指定官方 Google 账号
ccauth agy fingerprint work --model gemini-4-neon --effort low  # 测该官方账号的模型指纹，不切换账号
ccauth agy use agentrouter-main                      # 切到第三方中转站（自动注入 neon1 并优先原生变体）
ccauth agy model agentrouter-main gemini-4-neon1     # 锁定该中转站的反重力主模型（传 auto 恢复自动映射）
ccauth agy cheap agentrouter-main gemini-4-neon1     # 工具返回步骤改用指定模型省费
ccauth agy writer agentrouter-main gemini-4-neon1    # 标记【写作】的步骤改用写作模型
ccauth agy hint agentrouter-main on                  # 附加合并工具调用的省费系统提示

# Codex：纯第三方中转直连（不开分流）、切换直连模型、官方账号与多站分流
ccauth codex save lab-pro                            # 保存当前 Codex 官方 OAuth 登录态
ccauth codex use sub2api-plus --model gpt-6.2-sol    # 纯第三方中转直连（类似 CC Switch，不开分流）
ccauth codex direct-model gpt-6.2-astra              # 更换纯中转直连模式下的模型
ccauth codex use official lab-pro                    # 切回指定官方账号（自动恢复官方登录态）
ccauth codex fingerprint lab-pro --model gpt-6.3-astra --effort high --fast  # 测该官方账号的模型指纹，不切换账号
ccauth codex on --main gpt-6.1-sol --relay agentrouter-main  # 按需开启多站分流与故障转移
ccauth codex subagent gpt-6.1-sol
ccauth codex effort max
ccauth codex route-add sub2api-plus+sub2api-lite gpt-6.1-sol
ccauth codex off                                     # 关闭分流并恢复纯直连模式
```

### 4. 六角色多模型协作模式

```sh
ccauth collab on                                     # 开启协作模式并写入对应客户端全局规则
ccauth collab lead gemini                            # 主决策模型：claude（默认）| gemini（反重力）| codex
ccauth collab provider official                      # Gemini 渠道走反重力当前官方 Google 账号（或 official:work）
ccauth collab provider auto                          # 自动跟随第一栏反重力当前选择与实测可用站

# 配置各专项代理模型
ccauth collab writers gemini-4-neon-high,gemini-4-carbon-high
ccauth collab idea-model gemini-4-neon-xhigh
ccauth collab executor gpt-6.1-sol,gpt-6.2-sol
ccauth collab defender gpt-6.2-astra
ccauth collab figure gemini-4-neon-high,gpt-6.1-sol,gemini-4-neon-high

# 专项协作调用命令
ccauth collab review paper_zh.tex paper_en.tex -o review.md --venue ICML
ccauth collab explain exp_log.md -o summary.md
ccauth collab ideas baseline.md -o ideas.md --search --note "降低长序列显存开销"
ccauth collab exec ./experiments -t task.md -o exec_report.md
ccauth collab audit train.py metrics.csv -o audit.md
ccauth collab defend theorem.tex -o defense.md --note "核查定理 2 紧致性条件"
ccauth collab draw method.tex -d ./figures/arch --format pptx --note "16:9 学术低饱和三栏架构图"
```

### 5. 科研写作规则、违禁词与术语规范（联动 research-builder）

```sh
ccauth writing status                                # 查看写作规则启用状态与生效词库统计（默认启用）
ccauth writing on                                    # 开启全局写作规则提示词注入
ccauth writing off                                   # 关闭并从 CLAUDE.md / GEMINI.md / AGENTS.md 移除该节

# 一键从开源仓库 https://github.com/qzkinhit/research-builder 自动提取最新禁用词与术语替换表
ccauth writing sync-rb

# 插入或移除自定义违禁词（中英文皆可，支持逗号分隔批量插入）
ccauth writing ban add 黑科技,silver bullet,组合拳
ccauth writing ban rm 黑科技
ccauth writing ban list

# 新增或覆盖科研术语规范（误用/不规范词 -> 标准严谨术语）
ccauth writing term add "污染" "数据错误 (data error)" --note "泛指脏数据时统一称错误"
ccauth writing term add "拒绝约束" "否定约束 (Denial Constraint, DC)"
ccauth writing term list

# 扫描本地 LaTeX / Markdown / Word / PPT 文稿中的破折号、分号、违禁词与不规范术语
ccauth writing check main.tex appendix.tex
```

### 6. 调用日志与配置导入导出

```sh
# 查看统一调用日志（--source 可选 all | agy | codex | collab，支持 -f 实时跟随与 --json）
ccauth log -n 50
ccauth log --source codex -f

# 导出配置分享给朋友（加 --no-keys 导出不含密钥的纯净路由与协作模板）
ccauth export ~/Desktop/ccauth-config.json
ccauth export ~/Desktop/ccauth-template.json --no-keys

# 导入配置
ccauth import ~/Desktop/ccauth-config.json

# 查看 BiWrite 可以导入哪些站点 / 打开 BiWrite
ccauth biwrite
ccauth biwrite open
```

### 7. Claude Code 与 Gemini CLI 官方多账号切换

原有的单命令多账号免 `/login` 切换完整保留：

```sh
# Claude Code 官方多账号（切换前自动把当前活跃 token 回存至原 profile，切换后请重启 claude 会话）
ccauth save work
ccauth save personal
ccauth work                  # 等同于 ccauth use work
ccauth list
ccauth status

# 需要两个 Claude 官方账号在两个终端同时在线时，配合 CLAUDE_CONFIG_DIR 隔离运行：
CLAUDE_CONFIG_DIR=~/.claude-work claude

# Gemini CLI 官方多账号
ccauth gemini save work
ccauth gemini use work
ccauth gemini list
```

---

## 本地文件存储与安全设计

| 路径 | 说明 |
|---|---|
| `~/.ccauth/` | 本地主存储目录（权限 `700`，所有 JSON 凭据文件权限均为 `600`，可通过 `CCAUTH_HOME` 自定义） |
| `~/.ccauth/agy/sites/` 与 `providers/` | 统一中转站账号配置、API Key 与反重力启用列表 |
| `~/.ccauth/probe.json` | 模型可用性实测结果、接口类型、耗时与每日防封号检测计数缓存 |
| `~/.ccauth/codex/` | Codex 官方账号备份、分流路由配置与 `requests.jsonl` 调用日志 |
| `~/.ccauth/collab/` | 协作模式角色配置与 `calls.jsonl` 协作调用日志 |
| `~/.ccauth/writing/` | 写作规则开关、自定义违禁词、科研术语规范与 `research-builder` 同步词库 |
| `~/.ccauth/<名字>.json` | Claude Code 官方账号 profile（含写入前的 `claude.json.bak` 自动备份） |

安全原则：

1. **凭据不进进程参数**：macOS 钥匙串写入通过 `security -i` 标准输入完成，模型实测请求头通过 `curl --header @-` 标准输入传递，本机 `ps` 进程列表看不到任何 API Key 或 OAuth Token。
2. **绝不触碰 Claude 官方请求**：`ccauth` 对 Claude Code 仅做离线凭据文件与钥匙串条目切换，绝不启动本地代理拦截或记录 Claude 官方流量。
3. **官方与第三方身份严格隔离**：反重力切到第三方中转时使用独立的 `installation_id`，Google 官方 OAuth 令牌绝不发往任何第三方中转站。
4. 请勿将 `~/.ccauth` 目录放入公开同步网盘或 Git 仓库；分享配置给他人时请使用内置的「导出配置」功能（可按需选择脱敏导出）。

## 许可

MIT
