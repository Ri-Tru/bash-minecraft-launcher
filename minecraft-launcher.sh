#!/usr/bin/env bash
# ============================================================================
#  Bash Minecraft Launcher
#  纯 Bash 编写的 Minecraft 启动器：GUI、版本下载、Fabric、Modrinth Mod 安装。
#
#  用法: ./minecraft-launcher.sh [--backend auto|zenity|yad|kdialog|tui] [命令]
# ============================================================================

set -o pipefail

# 允许用户在启动前通过环境变量覆盖数据位置（测试时很有用）。
BASH_MC_SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)"
MODULE_DIR="$BASH_MC_SCRIPT_DIR/lib"
DATA_ROOT="${MC_LAUNCHER_HOME:-${XDG_DATA_HOME:-$HOME/.local/share}/bash-minecraft-launcher}"
CONFIG_FILE="${MC_LAUNCHER_CONFIG:-${XDG_CONFIG_HOME:-$HOME/.config}/bash-minecraft-launcher/config}"
# 统一成绝对路径，避免子 shell 切换工作目录后相对路径失效。
[[ $DATA_ROOT == /* ]] || DATA_ROOT="$PWD/$DATA_ROOT"
[[ $CONFIG_FILE == /* ]] || CONFIG_FILE="$PWD/$CONFIG_FILE"
BACKEND_ARG="${MC_LAUNCHER_BACKEND:-auto}"
BACKEND_SET=0
[[ -n ${MC_LAUNCHER_BACKEND:-} ]] && BACKEND_SET=1
CONFIG_LOADED=0
GUI_LOOP=0

# shellcheck source=lib/common.sh
source "$MODULE_DIR/common.sh"
# shellcheck source=lib/ms.sh
source "$MODULE_DIR/ms.sh"
# shellcheck source=lib/game.sh
source "$MODULE_DIR/game.sh"
# shellcheck source=lib/loaders.sh
source "$MODULE_DIR/loaders.sh"
# shellcheck source=lib/fabric.sh
source "$MODULE_DIR/fabric.sh"
# shellcheck source=lib/mods.sh
source "$MODULE_DIR/mods.sh"
# shellcheck source=lib/gui.sh
source "$MODULE_DIR/gui.sh"
# shellcheck source=lib/ui.sh
source "$MODULE_DIR/ui.sh"

usage() {
    cat <<EOF
$APP_NAME $APP_VERSION

用法:
  ./minecraft-launcher.sh [--backend 后端] [命令]

图形界面（不带命令时打开）:
  --backend auto|tk|zenity|yad|kdialog|tui
                              选择界面后端；auto 优先使用本地 Tk，tui 为终端菜单
  gui                         启动图形界面（等同于不带命令）

命令行:
  install <Minecraft版本>     下载/补全一个 Mojang 版本并设为当前版本
  fabric <Minecraft版本> [Loader版本]
                              安装 Fabric Loader（省略 Loader 时取最新稳定版）
  forge <Minecraft版本> [Forge版本]
                              安装 Forge（省略版本时取 recommended/latest）
  neoforge <Minecraft版本> [NeoForge版本]
                              安装 NeoForge（省略版本时取最新稳定/beta）
  launch <版本号> [--dry-run] 启动指定版本；--dry-run 只生成启动命令文件
  mods search <MC版本> <关键词...> [--loader fabric|forge|neoforge]
                              在 Modrinth 搜索兼容的 Mod（默认 fabric）
  mods install <项目ID或slug> <MC版本> [版本ID] [--loader fabric|forge|neoforge]
                              安装 Mod 及必需依赖（默认 fabric）
  mods list                   列出 mods 目录中的 JAR
  account status              查看当前账号
  account login [客户端ID]    使用微软设备码登录（需 Azure 公共客户端 ID）
  account offline             切换为离线账号
  account microsoft           切换回已保存的微软账号
  account logout              删除本地微软令牌并切换为离线账号
  status                      显示当前配置、已安装版本和 Mod 数量

选项:
  -h, --help                  显示本帮助
  -V, --version               显示版本号

环境变量:
  MC_LAUNCHER_HOME            数据目录（版本、资源、mods、日志）
                              默认: \${XDG_DATA_HOME:-~/.local/share}/bash-minecraft-launcher
  MC_LAUNCHER_CONFIG          配置文件路径
                              默认: \${XDG_CONFIG_HOME:-~/.config}/bash-minecraft-launcher/config
  MC_LAUNCHER_BACKEND         同 --backend
  LAUNCHER_DEBUG=1            将日志同时输出到 stderr

运行依赖:
  bash >= 4.3、aria2c、curl 或 wget（任选其一）、Java（启动游戏和运行 Forge/NeoForge 安装器时需要）
  图形界面需要 zenity、yad 或 kdialog 之一
  旧版原生库解压、Forge/NeoForge 安装需要 unzip 或 jar
  微软账号登录需要 curl，并在设置中填写自己的 Azure 公共客户端 ID
  主界面按钮推荐使用本地 Tcl/Tk：scripts/install_ui_deps.sh（只解包到 .ui-deps/，不修改系统）

说明:
  支持离线账号和微软账号；微软账号需要在设置中填写 Azure 客户端 ID。
  Mod 安装使用 Modrinth API，支持 Fabric、Forge 和 NeoForge。
EOF
}

# ---------------------------------------------------------------------------
# 初始化
# ---------------------------------------------------------------------------

runtime_init() {
    detect_platform
    load_config
    ensure_dirs || die "无法创建数据目录: $DATA_ROOT"
    MAIN_LOG="$LOG_DIR/launcher.log"
    CURRENT_LOG="$MAIN_LOG"
    {
        printf '\n===== %s 启动 %s =====\n' "$APP_NAME" "$(date '+%F %T')"
        printf '数据目录: %s\n配置: %s\n游戏目录: %s\n' "$DATA_ROOT" "$CONFIG_FILE" "$GAME_DIR"
    } >>"$MAIN_LOG" 2>/dev/null || true
}

# 图形界面模式下解析后端；auto 找不到任何对话框工具时给出明确错误。
setup_backend_for_gui() {
    if ! gui_detect "$BACKEND_ARG"; then
        if [[ $BACKEND_ARG == auto ]]; then
            die "没有找到可用的图形界面工具。请安装本地 Tcl/Tk 运行时（scripts/install_ui_deps.sh）或 zenity/yad/kdialog，或使用 --backend tui。"
        fi
        die "找不到指定的界面后端: $BACKEND_ARG"
    fi
    if [[ $GUI_BACKEND != tui ]] && ui_tk_available; then
        UI_TK_DIALOGS=1
        UI_TK_HANDOFF=1
    else
        UI_TK_DIALOGS=0
        UI_TK_HANDOFF=0
    fi
    if [[ $GUI_BACKEND == tui ]]; then
        if [[ ! -t 0 && ! -r /dev/tty ]]; then
            die "当前环境没有可用终端。请连接图形显示并安装本地 Tcl/Tk 或 zenity/yad/kdialog 后重试。"
        fi
        printf '%s\n' "未找到可用的图形界面工具，已切换到终端界面。安装本地 Tcl/Tk 或 zenity 后可获得图形界面。" >&2
    fi
}

# 命令行模式默认使用终端进度输出，除非用户明确指定了后端。
setup_backend_for_cli() {
    if (( BACKEND_SET )); then
        if ! gui_detect "$BACKEND_ARG"; then
            die "找不到指定的界面后端: $BACKEND_ARG"
        fi
    else
        GUI_BACKEND="tui"
    fi
    if [[ $GUI_BACKEND == tk ]] && ui_tk_available; then
        UI_TK_DIALOGS=1
    else
        UI_TK_DIALOGS=0
    fi
    UI_TK_HANDOFF=0
    return 0
}

# ---------------------------------------------------------------------------
# 命令行命令
# ---------------------------------------------------------------------------

cli_install() {
    local id=${1:-}
    [[ -n $id ]] || die "install 需要版本号，例如: install 1.21.4"
    valid_version_id "$id" || die "非法版本号: $id"
    setup_backend_for_cli
    if ! run_task "安装 Minecraft $id" task_install_version "$id"; then
        printf '安装失败，详见: %s\n' "$LATEST_TASK_LOG" >&2
        return 1
    fi
    CFG_SELECTED_VERSION=$id
    save_config || die "无法保存配置"
    printf '已安装 Minecraft %s，并设为当前版本。\n' "$id"
    printf '游戏目录: %s\n' "$GAME_DIR"
    printf '日志: %s\n' "$LATEST_TASK_LOG"
    return 0
}

_cli_install_base_if_needed() {
    local mc=$1
    if [[ ! -f "$VERSIONS_DIR/$mc/$mc.json" || ! -f "$VERSIONS_DIR/$mc/.complete" ]]; then
        printf '尚未安装完整的原版 Minecraft %s，先下载原版...\n' "$mc"
        if ! run_task "安装 Minecraft $mc" task_install_version "$mc"; then
            printf '原版安装失败，详见: %s\n' "$LATEST_TASK_LOG" >&2
            return 1
        fi
    fi
    return 0
}

cli_fabric() {
    local mc=${1:-} loader=${2:-} tmp id result_file
    [[ -n $mc ]] || die "fabric 需要 Minecraft 版本号，例如: fabric 1.21.4"
    valid_version_id "$mc" || die "非法 Minecraft 版本号: $mc"
    setup_backend_for_cli

    _cli_install_base_if_needed "$mc" || return 1

    if [[ -z $loader ]]; then
        tmp="$CACHE_DIR/.fabric-loaders-cli.$$.json"
        if ! fabric_fetch_loaders "$mc" "$tmp"; then
            rm -f -- "$tmp"
            printf '无法获取 Minecraft %s 的 Fabric Loader 列表\n' "$mc" >&2
            return 1
        fi
        if ! loader=$(fabric_choose_loader); then
            rm -f -- "$tmp"
            printf 'Minecraft %s 没有可用的 Fabric Loader\n' "$mc" >&2
            return 1
        fi
        rm -f -- "$tmp"
    fi
    valid_version_id "$loader" || die "非法 Fabric Loader 版本号: $loader"

    if ! run_task "安装 Fabric Loader" task_install_fabric "$mc" "$loader"; then
        printf 'Fabric 安装失败，详见: %s\n' "$LATEST_TASK_LOG" >&2
        return 1
    fi
    result_file="$CACHE_DIR/fabric-install-result"
    id=$(cat -- "$result_file" 2>/dev/null || true)
    [[ -n $id ]] || {
        printf 'Fabric 安装后未找到版本 ID\n' >&2
        return 1
    }
    CFG_SELECTED_VERSION=$id
    save_config || die "无法保存配置"
    printf 'Fabric Loader %s 已安装到 Minecraft %s。\n版本 ID: %s（已设为当前版本）\n' "$loader" "$mc" "$id"
    return 0
}

cli_forge() {
    local mc=${1:-} fver=${2:-} id
    [[ -n $mc ]] || die "forge 需要 Minecraft 版本号，例如: forge 1.21.4"
    valid_version_id "$mc" || die "非法 Minecraft 版本号: $mc"
    setup_backend_for_cli

    if [[ -z $fver ]]; then
        resolve_java_bin || die "找不到 Java，请先在设置中填写 Java 路径"
        fver=$(forge_choose_version "$mc") || die "Minecraft $mc 没有可用的 Forge 版本"
    fi
    valid_version_id "$fver" || die "非法 Forge 版本号: $fver"
    _cli_install_base_if_needed "$mc" || return 1

    if ! run_task "安装 Forge $fver" task_install_forge "$mc" "$fver"; then
        printf 'Forge 安装失败，详见: %s\n' "$LATEST_TASK_LOG" >&2
        return 1
    fi
    id=$(forge_version_id "$mc" "$fver")
    [[ -f "$VERSIONS_DIR/$id/$id.json" ]] || {
        printf 'Forge 安装后未找到版本: %s\n' "$id" >&2
        return 1
    }
    CFG_SELECTED_VERSION=$id
    save_config || die "无法保存配置"
    printf 'Forge %s 已安装到 Minecraft %s。\n版本 ID: %s（已设为当前版本）\n' "$fver" "$mc" "$id"
    return 0
}

cli_neoforge() {
    local mc=${1:-} nver=${2:-} id
    [[ -n $mc ]] || die "neoforge 需要 Minecraft 版本号，例如: neoforge 1.21.4"
    valid_version_id "$mc" || die "非法 Minecraft 版本号: $mc"
    setup_backend_for_cli

    if [[ -z $nver ]]; then
        resolve_java_bin || die "找不到 Java，请先在设置中填写 Java 路径"
        nver=$(neoforge_choose_version "$mc") || die "Minecraft $mc 没有可用的 NeoForge 版本"
    fi
    valid_version_id "$nver" || die "非法 NeoForge 版本号: $nver"
    _cli_install_base_if_needed "$mc" || return 1

    if ! run_task "安装 NeoForge $nver" task_install_neoforge "$mc" "$nver"; then
        printf 'NeoForge 安装失败，详见: %s\n' "$LATEST_TASK_LOG" >&2
        return 1
    fi
    id=$(neoforge_version_id "$nver")
    [[ -f "$VERSIONS_DIR/$id/$id.json" ]] || {
        printf 'NeoForge 安装后未找到版本: %s\n' "$id" >&2
        return 1
    }
    CFG_SELECTED_VERSION=$id
    save_config || die "无法保存配置"
    printf 'NeoForge %s 已安装到 Minecraft %s。\n版本 ID: %s（已设为当前版本）\n' "$nver" "$mc" "$id"
    return 0
}

cli_launch() {
    local id=${1:-} dry=${2:-0}
    [[ -n $id ]] || id=$(ui_selected_version_or_empty 2>/dev/null || true)
    [[ -n $id ]] || die "launch 需要版本号，例如: launch 1.21.4"
    valid_version_id "$id" || die "非法版本号: $id"
    [[ -f "$VERSIONS_DIR/$id/$id.json" ]] || die "版本未安装: $id"
    if [[ $dry != 0 && $dry != --dry-run && $dry != 1 ]]; then
        die "未知参数: $dry"
    fi
    [[ $dry == --dry-run ]] && dry=1
    setup_backend_for_cli

    if ! run_task "准备启动 Minecraft $id" task_launch "$id" "$dry"; then
        printf '启动失败，详见: %s\n' "$LATEST_TASK_LOG" >&2
        return 1
    fi
    if [[ $dry == 1 ]]; then
        printf '启动命令已写入: %s\n' "$LOG_DIR/last-launch-command.txt"
        printf '游戏目录: %s\n' "$GAME_DIR"
    else
        printf 'Minecraft %s 已启动。\n' "$id"
        printf '游戏日志: %s\n' "$LATEST_GAME_LOG"
    fi
    return 0
}

cli_mods() {
    local action=${1:-} project mc version tmp query loader="fabric"
    local -a pos=()
    shift || true
    setup_backend_for_cli

    while (($#)); do
        case $1 in
            --loader)
                [[ $# -ge 2 ]] || die "--loader 需要参数: fabric、forge 或 neoforge"
                loader=$2
                shift 2
                ;;
            --loader=*)
                loader=${1#--loader=}
                shift
                ;;
            *)
                pos+=("$1")
                shift
                ;;
        esac
    done
    case $loader in
        fabric|forge|neoforge) ;;
        *) die "非法加载器: $loader（可选 fabric、forge、neoforge）" ;;
    esac

    case $action in
        search)
            mc=${pos[0]:-}
            [[ -n $mc ]] || die "用法: mods search <MC版本> <关键词...> [--loader fabric|forge|neoforge]"
            valid_version_id "$mc" || die "非法 Minecraft 版本号: $mc"
            query="${pos[*]:1}"
            tmp="$CACHE_DIR/.mod-search-cli.$$.json"
            if ! modrinth_search "$query" "$mc" "$loader" "$tmp" 20; then
                rm -f -- "$tmp"
                printf '搜索失败\n' >&2
                return 1
            fi
            if [[ $(json_len /hits) == 0 ]]; then
                printf '没有找到兼容 Minecraft %s / %s 的 Mod。\n' "$mc" "$(ui_loader_label "$loader")"
            else
                printf '项目ID\t名称\t作者\t下载量\t简介\n'
                modrinth_search_rows
            fi
            rm -f -- "$tmp"
            ;;
        install)
            project=${pos[0]:-}
            mc=${pos[1]:-}
            version=${pos[2]:-}
            [[ -n $project && -n $mc ]] || die "用法: mods install <项目ID或slug> <MC版本> [版本ID] [--loader fabric|forge|neoforge]"
            [[ $project =~ ^[A-Za-z0-9._-]+$ ]] || die "非法 Modrinth 项目 ID: $project"
            valid_version_id "$mc" || die "非法 Minecraft 版本号: $mc"
            if ! run_task "安装 Mod $project" task_modrinth_install "$project" "$mc" "$loader" "$version"; then
                printf 'Mod 安装失败，详见: %s\n' "$LATEST_TASK_LOG" >&2
                return 1
            fi
            printf 'Mod 已安装到: %s\n' "$MODS_DIR"
            ;;
        list)
            local f
            while IFS= read -r f; do
                [[ -n $f ]] && printf '%s\n' "$f"
            done < <(mods_installed_files)
            ;;
        *)
            die "用法: mods search|install|list ... [--loader fabric|forge|neoforge]"
            ;;
    esac
}

cli_account() {
    local action=${1:-status} client_id now expires
    setup_backend_for_cli

    case $action in
        status|"")
            printf '账号: %s\n' "$(ms_account_display_name)"
            if ms_account_valid; then
                now=$(date +%s)
                expires=${MS_ACC_MC_EXPIRES_AT:-0}
                printf '类型: Microsoft\nUUID: %s\n' "$MS_ACC_UUID"
                if [[ $expires =~ ^[0-9]+$ ]] && (( expires > now )); then
                    printf 'Minecraft 访问令牌: 有效（启动时按需刷新）\n'
                else
                    printf 'Minecraft 访问令牌: 已过期（启动时自动刷新）\n'
                fi
            else
                if [[ ${CFG_ACCOUNT_TYPE:-offline} == microsoft ]]; then
                    printf '类型: Microsoft（登录信息缺失，需要重新登录）\n'
                else
                    printf '类型: 离线\n离线用户名: %s\n' "$CFG_USERNAME"
                fi
            fi
            ;;
        login)
            if ! have curl; then
                die "微软账号登录需要 curl"
            fi
            client_id=${2:-$(ms_client_id)}
            if ! valid_uuid "$client_id"; then
                die "请提供 Azure 客户端 ID：account login <UUID>（或先在设置中配置）"
            fi
            if [[ $client_id != "$CFG_MS_CLIENT_ID" ]]; then
                CFG_MS_CLIENT_ID=$client_id
                save_config || die "无法保存微软客户端 ID"
            fi
            if ! ms_request_device_code "$client_id"; then
                printf '无法开始微软设备码登录\n' >&2
                return 1
            fi
            printf '在浏览器中打开: %s\n输入代码: %s\n' "$MS_VERIFICATION_URI" "$MS_USER_CODE"
            if have xdg-open && [[ -n ${DISPLAY:-}${WAYLAND_DISPLAY:-} ]]; then
                xdg-open "$MS_VERIFICATION_URI" >/dev/null 2>&1 &
            fi
            if ! run_task "微软账号登录" task_ms_login_poll \
                "$client_id" "$MS_DEVICE_CODE" "$MS_INTERVAL" "$MS_EXPIRES_IN"; then
                printf '微软账号登录失败，详见: %s\n' "$LATEST_TASK_LOG" >&2
                return 1
            fi
            ms_account_load || true
            CFG_ACCOUNT_TYPE=microsoft
            save_config || die "无法保存账号配置"
            printf '微软账号登录成功: %s\n' "${MS_ACC_NAME:-?}"
            ;;
        offline)
            CFG_ACCOUNT_TYPE=offline
            save_config || die "无法保存配置"
            printf '已切换为离线账号: %s\n' "$CFG_USERNAME"
            ;;
        microsoft)
            if ! ms_account_load || [[ -z $MS_ACC_NAME || -z $MS_ACC_UUID ]]; then
                die "本地没有可用的微软账号，请先使用 account login 登录"
            fi
            CFG_ACCOUNT_TYPE=microsoft
            save_config || die "无法保存配置"
            printf '已切换为微软账号: %s\n' "$MS_ACC_NAME"
            ;;
        logout)
            ms_account_clear
            CFG_ACCOUNT_TYPE=offline
            save_config || die "无法保存配置"
            printf '已退出微软账号并切换为离线账号\n'
            ;;
        *)
            die "用法: account status|login [客户端ID]|offline|microsoft|logout"
            ;;
    esac
}

cli_status() {
    local id current mods_count l
    current=${CFG_SELECTED_VERSION:-未选择}
    printf '账号: %s\n' "$(ms_account_display_name)"
    printf '内存: %s MB\n' "$CFG_MEMORY"
    printf 'Java: %s\n' "$CFG_JAVA"
    printf '并发下载数: %s\n' "$CFG_THREADS"
    printf '数据目录: %s\n' "$DATA_ROOT"
    printf '游戏目录: %s\n' "$GAME_DIR"
    printf '当前版本: %s\n' "$current"
    printf '已安装版本:\n'
    while IFS= read -r id; do
        [[ -n $id ]] || continue
        l=$(version_loader "$id" || true)
        if [[ -n $l && $l != vanilla ]]; then
            printf '  - %s (%s)\n' "$id" "$(ui_loader_label "$l")"
        else
            printf '  - %s\n' "$id"
        fi
    done < <(installed_versions)
    mods_count=$(mods_installed_files | wc -l | tr -d ' ')
    printf 'Mod 数量: %s\n' "${mods_count:-0}"
    printf '日志目录: %s\n' "$LOG_DIR"
}

# ---------------------------------------------------------------------------
# 入口
# ---------------------------------------------------------------------------

main() {
    local command="" arg
    while (($#)); do
        case $1 in
            --backend)
                [[ $# -ge 2 ]] || die "--backend 需要参数"
                BACKEND_ARG=$2
                BACKEND_SET=1
                shift 2
                ;;
            --help|-h)
                usage
                return 0
                ;;
            --version|-V)
                printf '%s %s\n' "$APP_NAME" "$APP_VERSION"
                return 0
                ;;
            --)
                shift
                break
                ;;
            -*)
                die "未知选项: $1（使用 --help 查看帮助）"
                ;;
            *)
                command=$1
                shift
                break
                ;;
        esac
    done

    if (( ${BASH_VERSINFO[0]:-0} < 4 || (${BASH_VERSINFO[0]:-0} == 4 && ${BASH_VERSINFO[1]:-0} < 3) )); then
        printf '需要 Bash 4.3 或更高版本（当前 %s）。\n' "$BASH_VERSION" >&2
        exit 1
    fi
    if ! have awk || ! have sed || ! have grep; then
        die "缺少基础工具（awk/sed/grep）"
    fi
    if ! have aria2c && ! have curl && ! have wget; then
        die "缺少下载工具：请安装 aria2c、curl 或 wget"
    fi

    runtime_init

    if [[ -z $command ]]; then
        command="gui"
    fi

    case $command in
        gui)
            setup_backend_for_gui
            ui_main
            ;;
        install)
            cli_install "${1:-}"
            ;;
        fabric)
            cli_fabric "${1:-}" "${2:-}"
            ;;
        forge)
            cli_forge "${1:-}" "${2:-}"
            ;;
        neoforge)
            cli_neoforge "${1:-}" "${2:-}"
            ;;
        account)
            cli_account "$@"
            ;;
        launch)
            cli_launch "${1:-}" "${2:-0}"
            ;;
        mods)
            cli_mods "$@"
            ;;
        status)
            cli_status
            ;;
        help)
            usage
            ;;
        *)
            die "未知命令: $command（使用 --help 查看帮助）"
            ;;
    esac
}

main "$@"
