# pi-dotfiles

在多台机器之间同步 [pi coding agent](https://pi.dev) 的配置、扩展与 skills。

一条命令还原整套环境：

```bash
curl -fsSL https://raw.githubusercontent.com/m1911star/pi-dotfiles/main/bootstrap.sh | bash
```

---

## 设计原则

**只同步「源」，不同步「派生物」。** 凡是能用一条命令重新生成的东西（`node_modules`、模型缓存、索引库）都不进仓库；凡是丢了就找不回来的东西（本地扩展源码、skills、配置）才进仓库。

| | 内容 | 理由 |
|---|---|---|
| ✅ **同步** | `settings.json`（去掉本机专属键） | 核心配置 |
| | `open-tui.json` | TUI 外观 |
| | `extensions/*.ts` | 本地扩展源码，丢了没处找 |
| | `skills/` | 非 git 来源，必须自带 |
| | skill 软链映射 | `~/.pi/agent/skills` 里的相对软链 |
| | `qmd/index.yml` | pi-memory 依赖，路径已模板化 |
| | 插件包**声明** | 9 个包名，`pi install` 还原 |
| ❌ **不同步** | `auth.json` | 🔴 OAuth token，新机重新登录 |
| | `models-store.json` | `pi update --models` 重建 |
| | `sessions/` `missions/` `run-history.jsonl` | 运行时历史 |
| | `~/.pi/context-mode/` | 每机独立的索引库 |
| | `node_modules/` | `npm install` 重建（省下 156M） |
| | **宿主 app 专属资源** | 见下节 `EXPORT_EXCLUDE` |

装完的 pi 环境有 **156M**，这个仓库只有 **约 100KB** —— 纯配置与三个轻量 skill。

---

## 三条命令

```bash
pi-sync export     # 本机 → 仓库    改完配置后跑一次
pi-sync apply      # 仓库 → 本机    新机器上还原
pi-sync status     # 双向 diff      看哪里飘了
pi-sync doctor     # 环境检查 + 安全自检
```

都支持 `--dry-run`，先看清楚要动什么再动手。

```
$ pi-sync status

本机 ↔ 仓库 差异
  ✓ settings.json
  ✓ open-tui.json
  ≠ skills/pretty-mermaid
  ✗ skills/agent-reach                    本机不存在
  ...
  2 处差异
```

---

## 机器专属配置怎么办

代理地址这种东西每台机器不一样，硬同步过去会**直接让新机器断网**。

所以 `settings.json` 被拆成两层：

```
config/settings.base.json     ← 入库，所有机器共享
local.overrides.json          ← gitignore，仅本机
        ↓ apply 时深合并
~/.pi/agent/settings.json
```

自动拆出去的键：

`httpProxy` · `shellCommandPrefix` · `shellPath` · `npmCommand` · `sessionDir` · `externalEditor` · `trackingId`

`export` 时这些键会被剥离出 `settings.base.json`，`apply` 时再从 `local.overrides.json` 深合并回去。

### 默认为空

`local.overrides.example.json` **默认不含任何值**，`bootstrap.sh` 生成的 `local.overrides.json` 也是空的。

这是刻意的安全默认：预置一个错误的代理地址会让新机器**直接断网**，而漏配代理最多是慢一点、报错也一目了然。宁可漏配，不可错配。

### 需要代理时

编辑 `local.overrides.json`，然后重跑 `pi-sync apply`：

```json
{
  "httpProxy": "http://127.0.0.1:7890",
  "shellCommandPrefix": "export all_proxy=http://127.0.0.1:7890 no_proxy=localhost,127.0.0.1\n"
}
```

两个键分工不同，通常要一起配：

- `httpProxy` —— pi 自己发往模型 API 的请求走代理
- `shellCommandPrefix` —— 注入到每条 `bash` 命令前，让 agent 跑的 `curl` / `npm` 也走代理

端口按本机实际情况改（Clash 常见 `7890`，V2Ray 常见 `10809`）。改完执行：

```bash
pi-sync apply
```

### 其它常见用法

```json
{
  "externalEditor": "code --wait",
  "npmCommand": ["mise", "exec", "node@24", "--", "npm"]
}
```

要新增本机专属键，把键名加到 `bin/pi-sync` 的 `MACHINE_LOCAL_KEYS` 数组里，下次 `export` 就会自动拆出去。

---

## 宿主 app 专属资源（EXPORT_EXCLUDE）

有些扩展和 skill 依赖本机装了某个桌面 app。把它们同步到没装该 app 的机器上，不仅无用 —— skill 还会在系统提示里**宣传一个用不了的能力**，诱导模型去调一个不存在的二进制。

所以 `bin/pi-sync` 里有一个声明式排除表：

```js
const EXPORT_EXCLUDE = {
  extensions: ['orca-*'],       // Orca app 自己管理，装了的机器会自动重建
  skills: ['computer-use'],     // 发现桩，正文由 `orca` 二进制运行时提供
};
```

支持 `*` 通配符。`export` 时会把跳过的条目**明确打印出来**，不是默默忽略：

```
本地扩展 (~/.pi/agent/extensions)
  · orca-agent-status.ts  —— 已排除 (EXPORT_EXCLUDE.extensions)
  · orca-prefill.ts  —— 已排除 (EXPORT_EXCLUDE.extensions)
```

两个关键性质：

- **只影响「本机 → 仓库」。** 不会删除你本机的任何文件，Orca 在这台机器上照常工作
- **软链跟随排除。** 排掉 `computer-use` 后，指向它的软链也不会进 `manifest.json`，
  否则 `apply` 会在新机器上建出一条断链

### 想重新纳入

把对应条目从数组里删掉，重跑 `export` 即可：

```bash
# 例：另一台机器也装了 Orca，想把扩展同步过去
$EDITOR bin/pi-sync     # 删掉 extensions: ['orca-*']
pi-sync export
```

---

## Skills 来源与更新

仓库里的 skill 是**全量快照**，不追踪上游。这张表记录它们的出处，需要升级时从这里找回去：

| Skill | 上游 | 更新方式 |
|---|---|---|
| `pretty-mermaid` | [imxv/pretty-mermaid-skills](https://github.com/imxv/pretty-mermaid-skills) | `npx skills add imxv/pretty-mermaid-skills@pretty-mermaid -g -y` |
| `agent-reach` | [Panniantong/Agent-Reach](https://github.com/Panniantong/Agent-Reach) | 把 `docs/update.md` 的 URL 丢给 agent，它自己跑 |
| `find-skills` | [skills.sh](https://skills.sh/) | 单文件 5.4KB，直接改 |

### ⚠️ agent-reach 需要额外装 CLI

仓库里的 `agent-reach/` 只有 SKILL.md + 6 份 references（共24KB），它是个**注册桩**：
真正干活的是独立的 `agent-reach` Python CLI。只同步 skill 不同步 CLI，skill 会出现
在系统提示里但每条命令都会失败。新机器上要么先装 CLI：

```
帮我安装 Agent Reach：https://raw.githubusercontent.com/Panniantong/agent-reach/main/docs/install.md
```

要么把 `agent-reach` 加进 `EXPORT_EXCLUDE.skills` 一并排掉。

### 已排除且无上游的

`coding-wrapped`（27MB，字体 + 插图）查不到可回溯的发布源，且占原仓库 99.7% 体积，
权衡后不入库。**它只存在于原机器**，需要的话请手动另存备份。


---

## 新机器完整流程

```bash
# 1. 前置：node >= 20
curl -fsSL https://fnm.vercel.app/install | bash && fnm install 24

# 2. 一键引导（装 pi + 拉配置 + 装插件 + 装 skill 依赖）
curl -fsSL https://raw.githubusercontent.com/m1911star/pi-dotfiles/main/bootstrap.sh | bash

# 3. 登录（凭证从不同步，这步必须手动）
pi
> /login

# 4. 刷新模型列表 + 校验
pi update --models
pi-sync status
```

第 3 步是唯一无法自动化的环节 —— 这是有意的。

> **如果这台机器需要代理**：`bootstrap.sh` 生成的 `local.overrides.json` 是空的，
> 先按上面「需要代理时」填好再跑 `pi-sync apply`，否则 `/login` 可能连不上。

---

## 日常使用

```bash
# 装了新插件 / 改了配置之后
cd ~/pi-dotfiles
pi-sync export
git add -A && git commit -m "add xxx" && git push

# 另一台机器
git pull && pi-sync apply
```

建议加个别名：

```bash
echo "alias pi-sync='node ~/pi-dotfiles/bin/pi-sync'" >> ~/.zshrc
```

---

## 安全

- `auth.json` 在 `.gitignore` 里被**三重拦截**，且 `pi-sync doctor` 每次都会扫描仓库有没有混进凭证文件
- `local.overrides.json` 永不入库（代理地址算内网信息）
- `apply` 覆盖前会自动备份为 `*.pi-sync.bak`
- 所有写入路径都在 `~/.pi`、`~/.agents`、`~/.config/qmd` 之内

```bash
pi-sync doctor    # 推送前跑一下
```

---

## 目录结构

```
pi-dotfiles/
├── bin/pi-sync                    # 主脚本（纯 node，零依赖）
├── bootstrap.sh                   # 新机一键引导
├── manifest.json                  # 版本 / 包列表 / 软链映射（自动生成）
├── config/
│   ├── settings.base.json         # 共享配置
│   ├── open-tui.json
│   └── qmd-index.yml              # {{HOME}} 占位符
├── extensions/                    # 本地扩展源码（当前为空，见 EXPORT_EXCLUDE）
├── skills/                        # 3 个 skill（见 README「Skills 来源与更新」）
│   └── __pi_agent__/              # ~/.pi/agent/skills 下的实体目录
├── local.overrides.example.json
└── local.overrides.json           # gitignore
```

## 已知边界

- **只测过 macOS + Linux。** Windows 的软链需要管理员权限或开发者模式
- **skills 是全量快照**，不追踪上游更新。升级路径见上面「Skills 来源与更新」
- **node 版本不同步。** 只在 `manifest.json` 里记录导出时的版本，不一致会在 `doctor` 里提示
