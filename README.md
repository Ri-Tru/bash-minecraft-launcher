# Bash Minecraft Launcher

一个以 **Bash** 为主体的 Minecraft 启动器，带图形界面，支持从 Mojang 官方下载版本、启动游戏、安装 Fabric / Forge / NeoForge、在 Modrinth 搜索并安装 Mod，以及离线账号和微软账号登录。下载、安装、账号等业务逻辑由 Bash 完成；主窗口和二级页面使用本地 Tcl/Tk 绘制。

不依赖 Python、Node.js、Java 启动器框架或 `jq`。JSON 由仓库内的一个 awk 脚本解析；主界面与二级页面由本地 Tcl/Tk 自绘，Tk 不可用时才回退到系统已有的对话框工具（zenity / yad / kdialog）或终端界面。

界面参考 HMCL 的布局：左侧半透明侧边栏分 **账户 / 游戏 / 通用** 三组，放账号、实例管理、下载、资源管理和设置；右侧是 Minecraft 场景背景与右下角的“启动游戏”按钮；标题栏、关闭按钮和窗口圆角使用系统窗口管理器。版本选择、下载/安装、Mod 搜索等在对应子界面中完成。

![主界面](docs/screenshots/main-menu.png)

> 主界面与二级页面使用本地 Tcl/Tk 运行时绘制；窗口使用系统标题栏，关闭、移动和圆角由窗口管理器处理。

## 功能

- **HMCL 风格主界面**：本地 Tcl/Tk 窗口，半透明侧边栏、Minecraft 场景背景、账号头像、分组导航、按当前加载器切换的实例图标、Java 版本状态、右下角“启动游戏”按钮；使用系统标题栏退出，侧边栏项目点击即打开，不需要“选中列表项再点确定”。启动成功后启动器自动关闭
- **二级页面统一 Tk 自绘**：实例管理、下载、资源、设置、日志、首次设置、Mod 搜索/管理等页面，以及列表、按钮、输入框、确认、错误和进度窗口都使用同一套本地 Tk 主题，并使用系统标题栏；仅在 Tk 不可用时回退到 zenity/yad/kdialog 或 TUI
- **侧边栏风格统一**：二级页面的内容区使用与左侧边栏一致的磨砂背景，列表项使用与侧边栏相同的圆角行和悬停效果
- **直接绘制圆角按钮**：侧边栏行、列表行、按钮页、表单和弹窗按钮全部由 Tk 画布直接绘制，统一使用 12px 圆角、细描边和悬停配色；主操作按钮保留蓝色强调，不再依赖按钮 PNG 图片
- **窗口位置记忆**：点击功能按钮进入下一页面时，新窗口继承上一窗口的左上角位置；位置保存在数据目录的 `cache/ui-window.pos`，再次启动也会沿用。紧凑对话框继承当前页面位置，但不会覆盖页面锚点
- **页面交接无闪现**：页面输出选择、取消或返回结果后不会立刻关闭，而是等下一页完成显示并写入 ready 标记后才退出；进度、提示和确认窗口会叠在旧页面上，关闭后再由下一页接管
- **更少步骤**：下载/安装版本、Fabric、Forge、NeoForge 和 Mod 都直接执行，不再弹确认框和成功提示框
- **账号管理页**：可直接填写或修改微软客户端 ID，已登录时可从同一页面退出微软账号并切回离线账号
- **图形界面**：启动台、版本列表、单页设置、Mod 搜索、安装进度、日志查看
- **游戏下载**：读取 Mojang 官方版本清单，下载客户端、依赖库、资源索引与全部资源对象
- **完整性校验**：客户端/依赖库/资源按 SHA1 校验，失败自动重试；已存在的有效文件会跳过
- **aria2c 下载加速**：检测到系统安装 `aria2c` 时，文件下载优先交给 aria2c；aria2c 不可用或下载失败时自动回退到 curl/wget
- **启动游戏**：支持版本继承（Fabric/Forge/NeoForge Profile）、library rules、旧版 natives 解压、旧版 `minecraftArguments`
- **三种 Mod 加载器**：Fabric、Forge、NeoForge 都可从“游戏实例管理”直接安装；未安装原版时先自动下载原版
- **微软账号**：Microsoft OAuth 设备码登录 -> Xbox Live -> XSTS -> Minecraft Services -> 正版档案；令牌按需刷新，启动时使用 `msa` 账号参数
- **离线账号**：继续支持离线用户名与离线 UUID（`OfflinePlayer:<name>`）
- **Mod 安装**：Modrinth 搜索，按 MC 版本和当前加载器（Fabric/Forge/NeoForge）筛选，自动解析必需依赖；同一 Mod 升级时清理旧版本 JAR
- **本地 Mod**：按当前加载器检查对应元数据（`fabric.mod.json`、`META-INF/mods.toml` 等）后复制到 `mods/`
- **Mod 管理**：列出、删除已安装 JAR
- **日志**：任务日志、游戏日志、启动器日志；启动失败时在错误框中显示日志尾部；日志和调试命令文件会隐藏 Microsoft 访问令牌
- **终端回退**：没有图形环境时可用 `--backend tui`；CLI 提供 `install / fabric / forge / neoforge / launch / mods / account / status`

## 截图

| 账号管理 | 设置 | 版本列表 |
| --- | --- | --- |
| ![账号管理](docs/screenshots/account.png) | ![设置](docs/screenshots/settings.png) | ![版本列表](docs/screenshots/version-list.png) |

## 依赖

| 依赖 | 是否必需 | 说明 |
| --- | --- | --- |
| Bash ≥ 4.3 | 必需 | 使用了关联数组、`wait -n` 等特性 |
| aria2c、curl 或 wget | 至少一个 | 文件下载优先使用 aria2c，失败回退 curl/wget；微软账号登录和 OAuth/JSON API 请求必须使用 curl |
| Java | 启动与加载器安装必需 | 运行游戏以及 Forge/NeoForge 无界面安装器；需要满足基础版本的 Java 要求 |
| Tcl/Tk 本地运行时 | 首要图形界面 | 通过 `scripts/install_ui_deps.sh` 安装到仓库内 `.ui-deps/tcltk`；主窗口和所有二级页面都由它绘制；不调用 sudo、不修改系统包管理器 |
| zenity / yad / kdialog | 可选，Tk 不可用时回退 | 启动器会自动检测；Tk 不可用时回退到这些系统对话框工具，单页设置和首次设置使用 zenity 4.x 的 `--forms`，否则逐项输入 |
| unzip、jar | 部分功能需要 | 旧版 natives 解压、本地 Mod 元数据检查需要 unzip 或 jar；NeoForge 官方 Maven 不可用时的安装器镜像回退需要两者 |
| awk、sed、grep、sha1sum、md5sum | 必需 | 常见的 POSIX/系统工具 |

项目**不使用** `jq`、Python、Node.js、Java 启动器库或任何需要编译的组件。图形界面由本地 Tcl/Tk 自绘；只有 Tk 不可用时才需要 zenity/yad/kdialog 作为对话框回退。

主界面字体优先使用系统的 **Noto Sans CJK SC**；缺失时回退到仓库内附带的 **Unifont**（`assets/unifont-18.0.02.otf`），仍然找不到时回退到系统 Sans。

> **微软账号说明**：本项目不内置 Microsoft OAuth 客户端 ID。你需要在 Microsoft Entra ID 注册一个公共客户端应用（允许设备代码流），然后在“账号管理”或“设置”中填写它的“应用程序(客户端) ID”。详细步骤见下文“微软账号”一节。

### 安装与启动

```bash
chmod +x minecraft-launcher.sh
./minecraft-launcher.sh
```

也可以显式指定界面后端：

```bash
./minecraft-launcher.sh --backend tk
./minecraft-launcher.sh --backend zenity  # Tk 不可用时使用系统对话框
./minecraft-launcher.sh --backend tui       # 终端菜单（不需要图形环境）
```

主界面和二级页面都使用本地 Tcl/Tk 运行时。首次使用（或删除 `.ui-deps/` 后）执行一次：

```bash
scripts/install_ui_deps.sh
```

脚本把 Tcl/Tk 解包到仓库内 `.ui-deps/tcltk`，不调用 `sudo`、不修改系统包管理器。缺少该本地运行时（或系统没有 `wish`）时，启动器会回退到 zenity/yad/kdialog 对话框后端，功能不受影响。

首次启动只弹出一个表单，填好离线用户名和内存（可留空使用默认值）后进入主界面。

主界面采用 HMCL 风格侧边栏：

- **账户**：显示当前账号和类型（离线账户 / 微软账户），点击后进入账号管理页，可直接填写微软客户端 ID
- **游戏**：`实例管理`（启动当前版本、安装 Fabric/Forge/NeoForge、查看日志）、`下载`（直接下载/安装游戏版本）和 `资源管理`（搜索安装 Mod、本地安装 Mod、管理 Mod）
- **通用**：`设置`（用户名、内存、Java、游戏目录、并发下载数、微软客户端 ID）
- **右下角启动游戏**：直接启动当前选中的实例；没有当前实例时会打开实例管理
- **底部状态**：显示当前 Java 主版本（找不到 Java 时提示“Java 未找到”）

关闭窗口（右上角 **X**）即可退出。

> 提示：在 Wayland 桌面上，zenity 使用原生 Wayland 窗口；如果是在自动化截屏/X11 测试环境（如 Xvfb）里运行，需要设置 `GDK_BACKEND=x11`。

## 使用说明

### 1. 启动游戏

可以直接点击主界面右下角的 **启动游戏** 按钮启动当前版本；也可以进入 **游戏 → 实例管理**，在已安装版本列表中双击某个“启动游戏：版本”条目（或选中后按“确定”）。启动器会：

1. 如果所选版本不是当前版本，先保存选择；
2. 补齐缺失的客户端和依赖库（Fabric 库也会在这一步补全）；
3. 脱离启动器启动 Java；**启动成功后启动器自动退出**，不会重新弹出一个主界面窗口抢走游戏焦点。

如果 Minecraft 进程在最初几秒内退出，会弹出错误框并附上最近的任务日志。游戏控制台日志位于 `<数据目录>/logs/game-*.log`，Minecraft 自身的日志位于 `<游戏目录>/logs/latest.log`。

`launch <版本> --dry-run` 只生成启动命令文件和检查 Java，不会启动游戏，可用于排查命令行。

### 2. 游戏实例管理 → 下载/安装游戏

选择 **游戏实例管理 → 下载/安装游戏**：

- 列表直接显示最新 100 个版本、类型（正式版/快照）和本地状态（已安装/需补全/未安装）
- 选中未安装的版本会直接开始下载，不再有“是否安装”确认框和“安装成功”提示框；完成后自动设为当前版本并返回游戏实例管理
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

### 3. 游戏实例管理 → 安装 Fabric

选择 **游戏实例管理 → 安装Fabric**，在版本列表中选择 Minecraft 版本即可：

- 自动使用最新稳定版 Fabric Loader，不再询问是否使用该版本，也不再要求从列表挑选 Loader
- 如果所选原版尚未安装，会先下载原版，再安装 Fabric，两步自动完成
- 安装完成后 Fabric 版本自动设为当前版本并返回游戏实例管理

需要指定 Loader 版本时，可以使用命令行 `fabric <Minecraft版本> <Loader版本>`。Fabric 的 Profile 保存为 `versions/fabric-loader-<loader>-<mc>/`。

### 4. 游戏实例管理 → 安装 Forge

选择 **游戏实例管理 → 安装Forge**，再选择 Minecraft 版本：

- 从 Forge 官方 `promotions_slim.json` 中选择该 Minecraft 版本的 `recommended`；没有 `recommended` 时使用 `latest`
- 原版未安装时先自动下载原版
- 下载 Forge 安装器，创建最小 `launcher_profiles.json`（若不存在），以 `java -jar installer.jar --installClient <游戏目录>` 无界面安装
- 安装器生成的版本 ID 为 `<mc>-forge-<forge版本>`，安装完成后自动设为当前版本并返回游戏实例管理
- 需要安装器 Java 满足基础版本要求；很旧的 Forge 版本可能需要 Java 8，使用不兼容的 Java 时安装器会失败，错误框会显示日志尾部

需要指定 Forge 版本时使用命令行 `forge <Minecraft版本> <Forge版本>`。

### 5. 游戏实例管理 → 安装 NeoForge

选择 **游戏实例管理 → 安装NeoForge**，再选择 Minecraft 版本：

- NeoForge 版本按 Minecraft 版本映射：`1.21.4` → `21.4.x`、`1.21` → `21.0.x`，新的年份版本 `26.4.1` → `26.4.1.x`
- 优先使用最新稳定版；没有稳定版时使用最新 beta（例如 Minecraft 26.4.1 使用 `26.4.1.3-beta`）；忽略 alpha 与 snapshot
- 原版未安装时先自动下载原版；安装器生成 `neoforge-<版本>`，并自动设为当前版本
- 优先从官方 Maven 下载；官方 Maven 不可用时回退到 `neoforged.forgecdn.net`，并通过 `unzip`、`jar` 把安装器内的下载地址替换为镜像地址后重试

NeoForge 的现代 Maven 构件从 Minecraft 1.20.2 开始；1.20.1 的 NeoForge 属于旧构件，不在当前支持范围内。需要指定版本时使用命令行 `neoforge <Minecraft版本> <NeoForge版本>`。

### 6. 资源管理 → Mod

- **搜索安装Mod**：选择 **资源管理 → 搜索安装Mod**，输入关键词（留空浏览热门 Mod）；搜索结果已按当前 Minecraft 版本和加载器过滤。选中项目后会直接安装最新兼容版本，并递归安装所有 `required` 依赖，不再弹出版本选择列表。
- **本地安装Mod**：选择 **资源管理 → 本地安装Mod**，选择 `.jar`。Fabric 检查 `fabric.mod.json`，Forge 检查 `META-INF/mods.toml` 或 `mcmod.info`，NeoForge 检查 `META-INF/neoforge.mods.toml` 或 `META-INF/mods.toml`。
- **管理Mod**：选择 **资源管理 → 管理Mod**，列出 `mods/*.jar`，选中并确认后删除。

Mod 安装到 `<游戏目录>/mods/`。Modrinth 安装的项目记录在 `mods/.installed.tsv`，用于升级时删除同一项目的旧版本 JAR；本地安装的 Mod 不写入该清单。

Mod 安装的兼容性上下文来自当前加载器版本：当前版本是 Fabric/Forge/NeoForge 时直接使用它；当前版本是原版时，会让你选择一个已安装的加载器版本（同时显示加载器类型和 Minecraft 版本，不会修改当前版本）。如果还没有任何加载器版本，会提示先从“游戏实例管理”安装 Fabric、Forge 或 NeoForge。

### 7. 账号管理 → 微软账号

> 微软账号登录需要**你自己拥有一个经 Mojang 审核通过的 Azure 应用客户端 ID**。本项目不内置客户端 ID；仅完成 Azure 注册而不提交 Minecraft App ID 审核时，登录通常会在 Minecraft Services 阶段返回 `403 Invalid app registration`。

#### 准备 Azure 客户端 ID

1. 在 [Microsoft Azure Portal](https://portal.azure.com/) 打开 **Microsoft Entra ID → 应用注册 → 新注册**；
2. 账户类型选择包含“个人 Microsoft 账户”的选项；设备码流程不需要重定向 URI；
3. 在应用的 **身份验证** 中把“允许公共客户端流”设为 **是**；不需要客户端密码；
4. 记录 **应用程序(客户端) ID**（UUID）；
5. 按 Mojang 的 App ID 审核流程提交该客户端 ID（参考入口：<https://aka.ms/mce-reviewappid>），等待通过后再使用。未通过审核时，微软 OAuth 可能成功，但 `login_with_xbox` 会返回 `403 Invalid app registration`。

#### 在启动器中登录

1. 点击主界面的账号区域进入 **账号管理**；
2. 在“微软客户端 ID”输入框中填入客户端 ID，点击“微软登录”（也可以在“设置”里填写）；
3. 启动器会请求设备码、打开浏览器（若系统支持 `xdg-open`），并在确认框中显示要输入的代码；在浏览器完成登录后点击“确定”，启动器开始轮询授权结果；
4. 登录成功后账号文件保存到 `<数据目录>/accounts/microsoft.conf`（权限 600），主界面账号变为“名称（微软）”；再次点击 **账号管理** 可修改客户端 ID 或退出并切回离线账号。

OAuth 使用 `consumers` 租户和 `XboxLive.signin offline_access` 范围，随后依次调用 Xbox Live、XSTS、Minecraft Services 和 Minecraft 档案接口。Minecraft 访问令牌过期前会在启动时自动用 refresh token 刷新；游戏启动参数使用 `msa` 账号类型。启动命令日志和调试文件会把 `accessToken` / `session` 替换为 `<redacted>`。

#### 命令行账号操作

```bash
./minecraft-launcher.sh account login <Azure客户端ID>
./minecraft-launcher.sh account status
./minecraft-launcher.sh account offline
./minecraft-launcher.sh account microsoft
./minecraft-launcher.sh account logout
```

`account offline` 只切换账号类型，保留本地微软令牌；`account microsoft` 可切回已保存的账号；`account logout` 才会删除令牌。

### 8. 设置

设置是一个单页表单：顶部显示当前值，下面六个输入框 **只填写要修改的项目，留空保持不变**，点击“保存”即可：

| 设置 | 说明 |
| --- | --- |
| 用户名 | 离线账号，1-16 位字母、数字或下划线（使用微软账号时不生效） |
| 内存 | 512-65536 MB，传给 JVM 的 `-Xms` / `-Xmx` |
| Java 路径 | `java` 或可执行文件绝对路径；修改时会检查是否可运行 |
| 游戏目录 | 绝对路径；可以指向已有的 `.minecraft` 目录（不会自动搬移旧目录数据） |
| 并发下载数 | 1-16，默认 8 |
| 微软客户端 ID | Azure 公共客户端应用的 UUID；用于微软账号登录 |

**游戏实例管理 → 查看日志** 提供最近任务日志、最近游戏日志、启动器日志和打开日志目录。

### 默认路径

| 内容 | 默认路径 | 覆盖方式 |
| --- | --- | --- |
| 数据目录 | `${XDG_DATA_HOME:-~/.local/share}/bash-minecraft-launcher` | 环境变量 `MC_LAUNCHER_HOME` |
| 游戏目录 | `<数据目录>/minecraft` | 设置中修改 |
| 配置文件 | `${XDG_CONFIG_HOME:-~/.config}/bash-minecraft-launcher/config` | 环境变量 `MC_LAUNCHER_CONFIG` |
| 日志目录 | `<数据目录>/logs` | — |
| 微软账号令牌 | `<数据目录>/accounts/microsoft.conf`（权限 600） | — |

配置文件是简单的 `key=value` 文本；启动器读取时不会 `source` 它。

## 命令行用法

```text
./minecraft-launcher.sh [--backend auto|tk|zenity|yad|kdialog|tui] [命令]

gui                                      打开图形界面（默认）
install <Minecraft版本>                  下载/补全版本并设为当前版本
fabric <Minecraft版本> [Loader版本]      安装 Fabric（省略 Loader 取最新稳定版）
forge <Minecraft版本> [Forge版本]        安装 Forge（省略版本取 recommended/latest）
neoforge <Minecraft版本> [NeoForge版本]  安装 NeoForge（省略版本取最新稳定/beta）
launch <版本号> [--dry-run]              启动版本；--dry-run 只生成命令文件
mods search <MC版本> <关键词...> [--loader fabric|forge|neoforge]
                                          在 Modrinth 搜索兼容的 Mod
mods install <项目ID或slug> <MC版本> [版本ID] [--loader fabric|forge|neoforge]
                                          安装 Mod 及必需依赖
mods list                                列出 mods 目录中的 JAR
account status                           查看当前账号
account login [客户端ID]                 微软设备码登录（需已通过 Mojang 审核的 Azure 客户端 ID）
account offline                          切换为离线账号
account microsoft                        切换回已保存的微软账号
account logout                           删除本地微软令牌并切换为离线账号
status                                   查看配置与已安装版本
```

示例：

```bash
# 安装 1.21.4 原版
./minecraft-launcher.sh install 1.21.4

# 为 1.21.4 安装 Fabric 最新稳定版
./minecraft-launcher.sh fabric 1.21.4

# 为 1.21.4 安装 Forge recommended 版本
./minecraft-launcher.sh forge 1.21.4

# 为 1.21.4 安装 NeoForge
./minecraft-launcher.sh neoforge 1.21.4

# 搜索 Sodium
./minecraft-launcher.sh mods search 1.21.4 sodium

# 安装 Iris（会自动安装依赖 Sodium）
./minecraft-launcher.sh mods install YL57xq9U 1.21.4

# 搜索或安装 Forge Mod
./minecraft-launcher.sh mods search 1.21.4 jei --loader forge
./minecraft-launcher.sh mods install <项目ID> 1.21.4 --loader forge

# 微软账号登录（客户端 ID 必须先通过 Mojang 的 App ID 审核）
./minecraft-launcher.sh account login 00000000-0000-0000-0000-000000000000
./minecraft-launcher.sh account status

# 生成 Fabric 启动命令但不启动游戏
./minecraft-launcher.sh launch fabric-loader-0.16.14-1.21.4 --dry-run
```

CLI 命令默认使用终端进度输出；如果加 `--backend tk`、`--backend zenity` 等参数，也可以让 CLI 任务使用图形进度窗口。CLI 不会运行首次设置向导，未配置时使用默认值（用户名 `Player`、内存 `2048` 等）并在首次保存时写入配置。`account login` 打印设备码后会在终端等待；在浏览器完成登录即可。示例中的客户端 ID 只是格式占位符，必须替换为真实且已审核通过的 ID。

## 已验证环境

以下为开发时的实际端到端验证（x86_64 Linux，Bash 5.3，OpenJDK 27）：

- 从 Mojang 官方清单下载并安装 `26.4.1`：客户端、依赖库、资源索引、5404 个资源对象全部校验通过
- 本机安装 aria2c 1.37.0 时，`http_fetch`、`http_get_string` 与 `download_pool` 实际通过 aria2c 下载 `https://example.com/` 和本地 HTTP 测试文件，并通过 SHA1 校验；离线测试用假 aria2c/curl 覆盖优先调用和失败回退
- 安装 Minecraft `26.4.1` 的最新稳定版 Fabric Loader `0.20.1`；Fabric Profile 与依赖库下载成功
- 从 Modrinth 安装 Iris Shaders `1.12.5+26.4.1`：自动解析并安装必需依赖 Sodium `0.9.4+mc26.4`，`mods/.installed.tsv` 记录完整
- 安装并升级 Fabric API（`0.169.5+26.4.1` → `0.170.0+26.4.1`）：旧版本 JAR 自动移除，清单更新
- 使用 Fabric Profile 启动游戏：游戏窗口正常出现，日志确认 Fabric Loader 与 Iris、Sodium、Fabric API 等 Mod 完成加载
- Forge `26.4.1-68.0.1`：安装器任务实际执行成功，生成 `26.4.1-forge-68.0.1`；dry-run 启动命令包含 `ForgeBootstrap` 与 `--launchTarget forge_client`
- NeoForge `26.4.1.3-beta`：官方 Maven 不可达时自动使用镜像并修补安装器，实际安装成功并生成 `neoforge-26.4.1.3-beta`；dry-run 命令包含 `net.neoforged.fml.startup.Client` 和 NeoForge 参数
- 微软账号：设备码请求实际到达 Microsoft 端点，错误客户端 ID 能被正确识别并记录；账号文件、离线/微软启动凭据、占位符、日志令牌脱敏与命令行 dry-run 通过离线/本地测试。**由于测试环境没有已通过 Mojang 审核的 Azure 客户端 ID 和可用的 Minecraft 账号，未完成一次真实成功登录**
- 在 Xvfb 中验证：本地 Tcl/Tk 的主界面与二级页面（实例列表、下载版本列表、资源按钮页、设置/首次设置表单、日志列表与文本页、确认/错误/输入/进度窗口），包括双击列表项、返回/关闭、进度协议、保存设置和首次设置、窗口位置继承、页面交接时新旧窗口重叠、直接绘制按钮与列表行的悬停和点击
- 验证了“搜索 Mod → 选中 → 自动安装最新兼容版本（含依赖）→ 自动返回启动台”的新流程，全程没有版本选择框和成功弹窗
- 用一个假 Java 和最小版本验证了“主界面启动按钮 / 实例管理 → 启动成功 → 启动器自动退出”的调用链，假 Java 收到的用户名、版本和 classpath 参数正确
- `tests/run.sh` 的 114 项离线测试覆盖 JSON 解析、Unicode 转义、URL 编码、UUID 算法、路径安全、library rules、版本继承、启动命令生成、Forge/NeoForge 版本选择、加载器识别、微软账号存储/凭据/日志脱敏、aria2c 优先调用与失败回退、本地 Tk 运行时检测与自动后端选择等

对 x86_64 Linux 之外的平台，代码里有 `osx` / `windows` 的规则映射，但未做完整验证。

## 已知限制

- **微软账号不内置客户端 ID**。你提供的 Azure 公共客户端 ID 还必须通过 Mojang 的 App ID 审核；否则会在 Minecraft Services 登录阶段收到 `403 Invalid app registration`。微软登录需要 curl。
- 微软账号登录流程已实现并验证了请求/错误处理/本地凭据部分；由于没有已审核客户端 ID 和可用账号，本次未完成真实成功登录的端到端验证。
- **Mod 加载器支持 Fabric、Forge、NeoForge**，不支持 Quilt。不同加载器的 Mod 共用 `mods/` 目录，不能混用；需要隔离时切换游戏目录。
- 资源管理目前包含 Mod 的搜索安装、本地安装和管理；资源包与光影文件仍需在游戏目录中手动放置，尚未提供自动搜索/安装。
- 图形界面的“安装Fabric/Forge/NeoForge”固定使用各自的最新版本策略；需要指定 Loader 版本时使用 CLI。图形界面的“安装Mod”固定安装最新兼容版本；需要指定 Mod 版本时使用 CLI。
- NeoForge 仅支持现代 Maven 构件（Minecraft 1.20.2 及以上）；不处理 1.20.1 的旧 NeoForge 构件。Forge/NeoForge 安装器可能需要特定 Java 版本；极旧 Forge 版本可能使用不同的版本 ID 命名。
- 本次 Forge/NeoForge 验证使用了最小原版 JSON（未下载完整资源文件），已验证安装器实际执行与 dry-run 启动命令生成；没有在测试环境中完成带完整资源包的 Forge/NeoForge 实际入游。
- **启动成功后启动器会自动退出**，避免抢走游戏窗口的焦点；如果还想继续安装 Mod 或切换版本，需要重新打开启动器。
- Mod 搜索和依赖解析只使用 Modrinth API；不访问 CurseForge。
- 所有版本共用同一个游戏目录和 `mods/`。不同 Minecraft 版本/加载器可能因为共用 Mod 产生冲突；需要隔离时请在设置里切换到另一个游戏目录。
- 不自动下载 Java。启动前会检查已安装 Java 的主版本并给出错误提示；旧版 Minecraft 在新 Java 上可能无法运行，需要在设置中指定对应 Java。
- 不实现自定义分辨率、demo、快捷加入（quick play）等 feature 参数；这些 feature 规则按 `false` 处理。
- 版本 JSON 的 `jar` 字段（部分 Forge/第三方 Profile 用来指向另一个客户端 JAR）没有做特殊处理；Fabric Profile 不使用该字段。
- 主界面和二级页面都优先使用本地 Tcl/Tk 运行时，窗口使用系统标题栏，关闭、移动和圆角由窗口管理器处理；Tk 不可用时回退到 zenity/yad/kdialog 或 TUI。Tk 下的主界面、实例/下载/资源/设置/日志页面、列表、按钮、表单、消息、输入、进度窗口均已做 Xvfb/Openbox 交互验证，系统标题栏关闭按钮、页面交接、位置继承和键盘焦点均验证通过；yad 分支未在本机实测，TUI 使用编号选择。设置和首次设置仍保留 zenity 4.x forms 与逐项输入回退；本地 Mod 的文件选择使用 Tk 内置文件对话框。
- 页面交接仍使用独立 Tk 进程：旧页面等待下一页显示后退出，这不等于两个窗口同时存在时的实时拖动跟随。若需要父子窗口同步移动，需要改成单进程页面栈或多窗口架构。
- 本地 Tcl/Tk 运行时由 `scripts/install_ui_deps.sh` 通过系统仓库下载并解包到 `.ui-deps/tcltk`，不调用 `sudo`；该目录已被 `.gitignore` 忽略，删除后需要重新运行脚本，否则界面回退到系统对话框后端或终端。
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
- Forge `recommended/latest` 选择、NeoForge 版本前缀映射与稳定/beta 选择
- Fabric / Forge / NeoForge / 原版版本识别
- 微软账号文件权限与读写、离线/微软启动凭据、占位符替换、命令日志令牌脱敏、配置项读回
- 本地 Tk 运行时检测、TUI 模式回退、无 DISPLAY 回退

## 项目结构

```text
minecraft-launcher.sh     入口：参数解析、CLI、GUI 主循环启动
lib/
├── common.sh             配置、日志、网络下载池、哈希、UUID、JSON 读取封装
├── ms.sh                 微软设备码登录、Xbox/XSTS/Minecraft 交换、令牌刷新与账号存储
├── json.awk              极简 JSON → JSON Pointer 扁平表解析器（awk）
├── game.sh               版本清单、依赖收集、加载器识别、natives、启动
├── loaders.sh            Forge/NeoForge 版本探测、安装器执行与镜像回退
├── fabric.sh             Fabric Meta 与 Profile 安装
├── mods.sh               Modrinth 搜索/版本/依赖解析/安装、本地 Mod 管理
├── gui.sh                Tk 路由及 zenity / yad / kdialog / TUI 回退
├── ui.sh                 主界面、二级页面工作流、Tk 对话框封装
├── ui_main.tcl           本地 Tcl/Tk 主窗口（HMCL 式侧边栏）
├── ui_dialog.tcl         本地 Tcl/Tk 二级页面/对话框（列表、表单、消息、进度等）
├── ui_window_state.tcl   主窗口/二级页面位置继承与页面交接
└── ui_widgets.tcl        按钮/列表圆角控件直接绘制
scripts/
└── install_ui_deps.sh    下载并解包本地 Tcl/Tk 运行时（不使用 sudo）
assets/                   背景、图标与 Unifont 字体素材（由项目使用者提供）
assets/ui/                主窗口/二级页面背景、logo、头像、功能图标、输入框等资源（PNG）
tests/
├── run.sh                离线单元/集成测试
└── fixtures/             最小版本 JSON、Fabric Profile、Forge/NeoForge 元数据样例
docs/screenshots/         界面截图
```

> `assets/` 中为界面背景和图标素材（由项目使用者提供）；`assets/ui/` 中为处理后的界面资源。如果再分发，请确认原始素材的授权。

## 设计说明

- 主界面只保留五个功能入口：账号管理（账户区）、游戏实例管理、下载、资源管理、设置。游戏版本、安装加载器、日志归入“实例管理”，Mod 相关操作归入“资源管理”；右下角另有直接启动当前实例的按钮，侧边栏底部显示 Java 状态；主窗口与二级页面均使用本地 Tcl/Tk 绘制，窗口关闭由系统标题栏处理。启动成功后启动器直接退出，避免抢走游戏窗口焦点。
- 二级页面与主窗口共用场景背景、字体和配色，并使用系统标题栏；列表采用双击直接打开/执行，按钮页面单击即执行，表单页面使用“保存/取消”按钮，侧边栏提供返回入口。
- 按钮和列表行不再依赖按钮图片，而是在 Tk 画布上生成圆角多边形并按状态切换填充色；Tk 8.6 画布不支持逐像素透明，中性按钮使用与磨砂背景协调的实色。
- Forge 和 NeoForge 使用官方无界面安装器完成客户端安装，生成标准的继承版本 JSON 后复用同一套依赖收集与启动逻辑；NeoForge 在官方 Maven 不可达时使用镜像并修补安装器下载地址。
- 微软账号使用 OAuth 设备码流程；refresh token 与 Minecraft 访问令牌保存在权限 600 的文件中，启动命令日志会对令牌脱敏。
- JSON 解析器把 JSON 展平成 `路径<TAB>类型<TAB>值`，由 Bash 加载到关联数组；数组下标是 JSON Pointer。这样可以在 Bash 中完成版本继承、rules 判断和 Modrinth 数据读取，而不需要 `jq` 或 Python。
- 下载使用 Bash 作业控制 + `wait -n` 实现并发池；每个 worker 下载到临时文件，校验 SHA1 后再原子 `mv` 到目标位置。常规文件型下载收口到 `http_fetch`：检测到 aria2c 时优先调用 aria2c，失败后回退到 curl/wget；NeoForge 官方/镜像探测使用带短连接超时的 `_nf_get`，同样优先 aria2c 并回退 curl/wget。进度协议只有两种行：`# 文本` 和 `0-100` 的百分比，Tk（以及回退的 zenity/yad）进度窗口都读取这套协议。
- 调用 aria2c 时显式指定目录、文件名、重试和分段参数，并忽略 `~/.aria2/aria2.conf` 中的目录/改名/钩子等配置（`http_proxy` 等环境变量仍生效），避免与启动器自身的下载管理冲突；最终 SHA1 校验仍由启动器完成。
- 启动命令以数组方式构建，占位符按版本 JSON 中的定义替换，不经过额外 shell 解析，因此路径中的空格不会破坏参数。
- 游戏进程用 `nohup` 脱离启动器，工作目录设为游戏目录（与官方启动器一致）；启动器只负责确认进程在最初几秒仍存活。

## 第三方服务

- Mojang 版本清单 / 资源：`piston-meta.mojang.com`、`piston-data.mojang.com`、`libraries.minecraft.net`、`resources.download.minecraft.net`
- Fabric Meta：`meta.fabricmc.net`
- Forge：`files.minecraftforge.net`、`maven.minecraftforge.net`
- NeoForge：`maven.neoforged.net`（官方源不可用时回退到 `neoforged.forgecdn.net`）
- Modrinth API：`api.modrinth.com`
- Microsoft 登录：`login.microsoftonline.com`、`user.auth.xboxlive.com`、`xsts.auth.xboxlive.com`、`api.minecraftservices.com`

本项目与 Mojang、Fabric、NeoForged、Modrinth、Microsoft 没有关联。Minecraft 是 Mojang Studios 的商标。

## 许可

[MIT](LICENSE)
