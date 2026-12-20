# Bash Minecraft Launcher

一个用 **纯 Bash** 编写的 Minecraft 启动器，带图形界面，支持从 Mojang 官方下载版本、启动游戏、安装 Fabric Loader、在 Modrinth 搜索并安装 Mod。

不依赖 Python、Node.js、Java 启动器框架或 `jq`。JSON 由仓库内的一个 awk 脚本解析，界面使用系统已有的对话框工具（zenity / yad / kdialog）。

界面参考 HMCL / PCL 的布局：主界面直接列出已安装版本和全部功能入口（下载、Fabric、Mod、设置、日志等），不设“更多功能”二级菜单；只有必须选择版本、搜索 Mod 或编辑设置时才打开对话框。

![主界面](docs/screenshots/main-menu.png)

## 功能

- **单页启动台**：已安装版本（点击即启动）与下载、Fabric、Mod、设置、日志等入口全部放在主界面，启动成功后自动关闭启动器
- **更少步骤**：下载/安装版本、Fabric 和 Mod 都直接执行，不再弹确认框和成功提示框
- **图形界面**：启动台、版本列表、单页设置、Mod 搜索、安装进度、日志查看
- **游戏下载**：读取 Mojang 官方版本清单，下载客户端、依赖库、资源索引与全部资源对象
- **完整性校验**：客户端/依赖库/资源按 SHA1 校验，失败自动重试；已存在的有效文件会跳过
- **启动游戏**：支持版本继承（Fabric Profile）、library rules、旧版 natives 解压、旧版 `minecraftArguments`
- **离线账号**：按 Java `UUID.nameUUIDFromBytes("OfflinePlayer:" + name)` 规则生成离线 UUID
- **Fabric Loader**：从 Fabric Meta 自动选择最新稳定版 Loader，原版未安装时先自动下载原版
- **Mod 安装**：Modrinth 搜索、按 MC 版本与 Fabric 筛选、自动解析必需依赖；同一 Mod 升级时清理旧版本 JAR
- **本地 Mod**：选择 `.jar` 复制到 `mods/`，会检查是否包含 `fabric.mod.json`
- **Mod 管理**：列出、删除已安装 JAR
- **日志**：任务日志、游戏日志、启动器日志；启动失败时在错误框中显示日志尾部
- **终端回退**：没有图形环境时可用 `--backend tui`；CLI 提供 `install / fabric / launch / mods / status`

## 截图

| 设置 | 版本列表 |
| --- | --- |
| ![设置](docs/screenshots/settings.png) | ![版本列表](docs/screenshots/version-list.png) |

## 依赖

| 依赖 | 是否必需 | 说明 |
| --- | --- | --- |
| Bash ≥ 4.3 | 必需 | 使用了关联数组、`wait -n` 等特性 |
| curl 或 wget | 必需 | 所有网络请求；文件下载二者任选其一 |
| Java | 启动时必需 | 需要满足所选版本的 Java 主版本要求（由版本 JSON 决定） |
| zenity / yad / kdialog | 图形界面必需 | 启动器会自动检测。主界面是通用列表，所有后端都可用；单页设置和首次设置使用 zenity 4.x 的 `--forms`，旧版 zenity、yad、kdialog 和 TUI 会改为逐项输入 |
| unzip 或 jar | 部分旧版本/本地 Mod 检查需要 | 旧版 natives 解压需要；现代版本直接从 classpath 加载本地库，通常不需要解压 |
| awk、sed、grep、sha1sum、md5sum | 必需 | 常见的 POSIX/系统工具 |

项目**不使用** `jq`、Python、Node.js、Java 启动器库或任何需要编译的组件。想要图形界面就必须有某种对话框工具，这是唯一无法用 Bash 自己绘制的部分。

### 安装与启动

```bash
chmod +x minecraft-launcher.sh
./minecraft-launcher.sh
```

也可以显式指定界面后端：

```bash
./minecraft-launcher.sh --backend zenity
./minecraft-launcher.sh --backend tui       # 终端菜单（不需要图形环境）
```

首次启动只弹出一个表单，填好离线用户名和内存（可留空使用默认值）后进入主界面。

主界面把已安装版本（点击即启动）和 **下载/安装游戏、安装Fabric、安装Mod、本地安装Mod、管理Mod、设置、查看日志、退出** 全部列在同一个列表里；选中后按“确定”或双击即可，不再需要“更多功能”这类二级菜单。点击 **退出** 或关闭窗口即可退出。

> 提示：在 Wayland 桌面上，zenity 使用原生 Wayland 窗口；如果是在自动化截屏/X11 测试环境（如 Xvfb）里运行，需要设置 `GDK_BACKEND=x11`。

## 使用说明

### 1. 启动游戏

主界面顶部列出已安装的版本，当前版本排在第一行。双击某个“启动游戏：版本”条目（或选中后按“确定”）后，启动器会：

1. 如果所选版本不是当前版本，先保存选择；
2. 补齐缺失的客户端和依赖库（Fabric 库也会在这一步补全）；
3. 脱离启动器启动 Java；**启动成功后启动器自动退出**，不会重新弹出一个主界面窗口抢走游戏焦点。

如果 Minecraft 进程在最初几秒内退出，会弹出错误框并附上最近的任务日志。游戏控制台日志位于 `<数据目录>/logs/game-*.log`，Minecraft 自身的日志位于 `<游戏目录>/logs/latest.log`。

`launch <版本> --dry-run` 只生成启动命令文件和检查 Java，不会启动游戏，可用于排查命令行。

### 2. 主界面 → 下载/安装游戏

选择主界面的 **下载/安装游戏**：

- 列表直接显示最新 100 个版本、类型（正式版/快照）和本地状态（已安装/需补全/未安装）
- 选中未安装的版本会直接开始下载，不再有“是否安装”确认框和“安装成功”提示框；完成后自动返回主界面并设为当前版本
- 选中已安装的版本只会把它切换为当前版本，不会重复下载
- 列表底部有 **手动输入版本号…** 和 **刷新版本清单**，清单之外的旧版本也可以安装

下载内容位于游戏目录：

```
<游戏目录>/
├── versions/<版本号>/<版本号>.json
├── versions/<版本号>/<版本号>.jar
├── versions/<版本号>/natives/
├── libraries/
└── assets/
    ├── indexes/
    └── objects/
```

### 3. 主界面 → 安装 Fabric

选择主界面的 **安装Fabric**，在版本列表中选择 Minecraft 版本即可：

- 自动使用最新稳定版 Fabric Loader，不再询问是否使用该版本，也不再要求从列表挑选 Loader
- 如果所选原版尚未安装，会先下载原版，再安装 Fabric，两步自动完成
- 安装完成后 Fabric 版本自动设为当前版本并返回主界面

需要指定 Loader 版本时，可以使用命令行 `fabric <Minecraft版本> <Loader版本>`。Fabric 的 Profile 保存为 `versions/fabric-loader-<loader>-<mc>/`。

### 4. 主界面 → Mod

- **安装Mod**：选择主界面的“安装Mod”，输入关键词（留空浏览热门 Mod）；搜索结果已按当前 Minecraft 版本和 Fabric 过滤。选中项目后会直接安装最新兼容版本，并递归安装所有 `required` 依赖，不再弹出版本选择列表。
- **本地安装Mod**：选择主界面的“本地安装Mod”，选择 `.jar`；必须包含 `fabric.mod.json`，否则会拒绝。
- **管理Mod**：选择主界面的“管理Mod”，列出 `mods/*.jar`，选中并确认后删除。

Mod 安装到 `<游戏目录>/mods/`。Modrinth 安装的项目记录在 `mods/.installed.tsv`，用于升级时删除同一项目的旧版本 JAR；本地安装的 Mod 不写入该清单。

Mod 安装的兼容性上下文来自当前选择的 Fabric 版本。如果主界面当前版本不是 Fabric，会先让你选择一个已安装的 Fabric 版本（不会修改主界面的当前版本）；如果还没有 Fabric，会询问是否现在安装。

### 5. 主界面 → 设置

设置是一个单页表单：顶部显示当前值，下面五个输入框 **只填写要修改的项目，留空保持不变**，点击“保存”即可：

| 设置 | 说明 |
| --- | --- |
| 用户名 | 离线账号，1-16 位字母、数字或下划线 |
| 内存 | 512-65536 MB，传给 JVM 的 `-Xms` / `-Xmx` |
| Java 路径 | `java` 或可执行文件绝对路径；修改时会检查是否可运行 |
| 游戏目录 | 绝对路径；可以指向已有的 `.minecraft` 目录（不会自动搬移旧目录数据） |
| 并发下载数 | 1-16，默认 8 |

主界面的 **查看日志** 入口提供最近任务日志、最近游戏日志、启动器日志和打开日志目录。

### 默认路径

| 内容 | 默认路径 | 覆盖方式 |
| --- | --- | --- |
| 数据目录 | `${XDG_DATA_HOME:-~/.local/share}/bash-minecraft-launcher` | 环境变量 `MC_LAUNCHER_HOME` |
| 游戏目录 | `<数据目录>/minecraft` | 设置中修改 |
| 配置文件 | `${XDG_CONFIG_HOME:-~/.config}/bash-minecraft-launcher/config` | 环境变量 `MC_LAUNCHER_CONFIG` |
| 日志目录 | `<数据目录>/logs` | — |

配置文件是简单的 `key=value` 文本；启动器读取时不会 `source` 它。

## 命令行用法

```text
./minecraft-launcher.sh [--backend auto|zenity|yad|kdialog|tui] [命令]

gui                                      打开图形界面（默认）
install <Minecraft版本>                  下载/补全版本并设为当前版本
fabric <Minecraft版本> [Loader版本]      安装 Fabric（省略 Loader 取最新稳定版）
launch <版本号> [--dry-run]              启动版本；--dry-run 只生成命令文件
mods search <MC版本> <关键词...>         在 Modrinth 搜索兼容的 Fabric Mod
mods install <项目ID或slug> <MC版本> [版本ID]
                                          安装 Mod 及必需依赖
mods list                                列出 mods 目录中的 JAR
status                                   查看配置与已安装版本
```

示例：

```bash
# 安装 1.21.4 原版
./minecraft-launcher.sh install 1.21.4

# 为 1.21.4 安装 Fabric 最新稳定版
./minecraft-launcher.sh fabric 1.21.4

# 搜索 Sodium
./minecraft-launcher.sh mods search 1.21.4 sodium

# 安装 Iris（会自动安装依赖 Sodium）
./minecraft-launcher.sh mods install YL57xq9U 1.21.4

# 生成 Fabric 启动命令但不启动游戏
./minecraft-launcher.sh launch fabric-loader-0.16.14-1.21.4 --dry-run
```

CLI 命令默认使用终端进度输出；如果加 `--backend zenity` 等参数，也可以让 CLI 任务使用图形进度窗口。CLI 不会运行首次设置向导，未配置时使用默认值（用户名 `Player`、内存 `2048` 等）并在首次保存时写入配置。

## 已验证环境

以下为开发时的实际端到端验证（x86_64 Linux，Bash 5.3，OpenJDK 27）：

- 从 Mojang 官方清单下载并安装 `26.4.1`：客户端、依赖库、资源索引、5404 个资源对象全部校验通过
- 安装 Minecraft `26.4.1` 的最新稳定版 Fabric Loader `0.20.1`；Fabric Profile 与依赖库下载成功
- 从 Modrinth 安装 Iris Shaders `1.12.5+26.4.1`：自动解析并安装必需依赖 Sodium `0.9.4+mc26.4`，`mods/.installed.tsv` 记录完整
- 安装并升级 Fabric API（`0.169.5+26.4.1` → `0.170.0+26.4.1`）：旧版本 JAR 自动移除，清单更新
- 使用 Fabric Profile 启动游戏：游戏窗口正常出现，日志确认 Fabric Loader 与 Iris、Sodium、Fabric API 等 Mod 完成加载
- 本轮界面重构后在 Xvfb 中验证：主界面同一个列表展示已安装版本与全部功能入口、直接进入设置/版本列表、单页设置保存、版本列表与已安装版本快速切换、首次设置单表单、进度窗口
- 验证了“搜索 Mod → 选中 → 自动安装最新兼容版本（含依赖）→ 自动返回启动台”的新流程，全程没有版本选择框和成功弹窗
- 用一个假 Java 和最小版本验证了“主界面 → 版本启动项 → 成功后启动器自动退出”的调用链，假 Java 收到的用户名、版本和 classpath 参数正确
- `tests/run.sh` 的 56 项离线测试覆盖 JSON 解析、Unicode 转义、URL 编码、UUID 算法、路径安全、library rules、版本继承、启动命令生成等

对 x86_64 Linux 之外的平台，代码里有 `osx` / `windows` 的规则映射，但未做完整验证。

## 已知限制

- **只支持离线账号**，没有 Microsoft OAuth 登录；在线模式（online-mode）服务器无法用该账号进入。客户端会使用类似 `Player` 的离线用户名。
- **Mod 加载器只支持 Fabric**；不安装 Forge、NeoForge、Quilt。本地 Mod 仅接受带 `fabric.mod.json` 的 JAR。
- 图形界面的“安装Fabric”固定使用最新稳定版 Loader；需要指定 Loader 时使用 CLI。图形界面的“安装Mod”固定安装最新兼容版本；需要指定 Mod 版本时使用 CLI。
- **启动成功后启动器会自动退出**，避免抢走游戏窗口的焦点；如果还想继续安装 Mod 或切换版本，需要重新打开启动器。
- Mod 搜索和依赖解析只使用 Modrinth API；不访问 CurseForge。
- 所有版本共用同一个游戏目录和 `mods/`。不同 Minecraft 版本可能会因为共用 Mod 产生冲突；需要隔离时请在设置里切换到另一个游戏目录。
- 不自动下载 Java。启动前会检查已安装 Java 的主版本并给出错误提示；旧版 Minecraft 在新 Java 上可能无法运行，需要在设置中指定对应 Java。
- 不实现自定义分辨率、demo、快捷加入（quick play）等 feature 参数；这些 feature 规则按 `false` 处理。
- 版本 JSON 的 `jar` 字段（部分 Forge/第三方 Profile 用来指向另一个客户端 JAR）没有做特殊处理；Fabric Profile 不使用该字段。
- 主界面和版本列表是通用列表，在所有后端都可用（yad 未在本机实际验证）。单页设置和首次设置依赖 zenity 4.x 的 forms；旧版 zenity、yad、kdialog 和 TUI 会改为逐项输入。kdialog 的菜单在 Xvfb 下做过基本验证，但其进度条依赖会话 D-Bus 与可写的用户配置目录。
- 自动更新、多语言、皮肤/披风、Realms、服务器列表管理等不在范围内。

## 测试

```bash
tests/run.sh
```

离线测试会在 `.tmp/tests` 生成测试数据，不需要网络。测试内容包括：

- `lib/json.awk`：对象/数组、转义、Unicode 代理对、JSON Pointer 转义、根数组
- URL 编码、maven 坐标到路径
- 离线 UUID 与 Java 的 `UUID.nameUUIDFromBytes` 结果一致
- 路径穿越/绝对路径拒绝、用户名与版本号校验
- os / feature 规则、版本继承、library 的 artifact / natives / classifier 处理
- 启动命令生成、占位符替换、JVM 参数合并

## 项目结构

```text
minecraft-launcher.sh     入口：参数解析、CLI、GUI 主循环启动
lib/
├── common.sh             配置、日志、网络下载池、哈希、UUID、JSON 读取封装
├── json.awk              极简 JSON → JSON Pointer 扁平表解析器（awk）
├── game.sh               版本清单、依赖收集、安装、natives、启动
├── fabric.sh             Fabric Meta 与 Profile 安装
├── mods.sh               Modrinth 搜索/版本/依赖解析/安装、本地 Mod 管理
├── gui.sh                zenity / yad / kdialog / TUI 对话框与进度窗口
└── ui.sh                 启动台、版本列表、单页设置、Mod 与日志工作流
tests/
├── run.sh                离线单元/集成测试
└── fixtures/             最小版本 JSON、Fabric Profile、JSON 解析样例
docs/screenshots/         界面截图
```

## 设计说明

- 主界面把所有入口放在同一个列表中：已安装版本直接作为“启动游戏：版本”条目，下载/安装游戏、安装Fabric、安装Mod、本地安装Mod、管理Mod、设置、查看日志、退出也各占一行，不再需要“更多功能”二级菜单。启动成功后启动器直接退出，避免抢走游戏窗口焦点。
- JSON 解析器把 JSON 展平成 `路径<TAB>类型<TAB>值`，由 Bash 加载到关联数组；数组下标是 JSON Pointer。这样可以在纯 Bash 中完成版本继承、rules 判断和 Modrinth 数据读取，而不需要 `jq` 或 Python。
- 下载使用 Bash 作业控制 + `wait -n` 实现并发池；每个 worker 下载到临时文件，校验 SHA1 后再原子 `mv` 到目标位置。进度协议只有两种行：`# 文本` 和 `0-100` 的百分比，便于 zenity/yad 进度窗口使用。
- 启动命令以数组方式构建，占位符按版本 JSON 中的定义替换，不经过额外 shell 解析，因此路径中的空格不会破坏参数。
- 游戏进程用 `nohup` 脱离启动器，工作目录设为游戏目录（与官方启动器一致）；启动器只负责确认进程在最初几秒仍存活。

## 第三方服务

- Mojang 版本清单 / 资源：`piston-meta.mojang.com`、`piston-data.mojang.com`、`libraries.minecraft.net`、`resources.download.minecraft.net`
- Fabric Meta：`meta.fabricmc.net`
- Modrinth API：`api.modrinth.com`

本项目与 Mojang、Fabric、Modrinth 没有关联。Minecraft 是 Mojang Studios 的商标。

## 许可

[MIT](LICENSE)
