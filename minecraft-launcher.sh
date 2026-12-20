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
# shellcheck source=lib/game.sh
source "$MODULE_DIR/game.sh"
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
  --backend auto|zenity|yad|kdialog|tui
                              选择对话框后端；auto 自动检测，tui 为终端菜单
  gui                         启动图形界面（等同于不带命令）

命令行:
  install <Minecraft版本>     下载/补全一个 Mojang 版本并设为当前版本
  fabric <Minecraft版本> [Loader版本]
                              安装 Fabric Loader（省略 Loader 时取最新稳定版）
  launch <版本号> [--dry-run] 启动指定版本；--dry-run 只生成启动命令文件
  mods search <MC版本> <关键词...>
                              在 Modrinth 搜索兼容的 Fabric Mod
  mods install <项目ID或slug> <MC版本> [版本ID]
                              安装 Mod 及必需依赖（Fabric）
  mods list                   列出 mods 目录中的 JAR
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
  bash >= 4.3、curl 或 wget、Java（运行游戏时需要）
  图形界面需要 zenity、yad 或 kdialog 之一
  旧版原生库解压需要 unzip 或 jar（现代版本通常直接从 classpath 加载本地库）

说明:
  当前使用离线账号（用户名在设置中修改），不支持微软正版登录。
  Mod 安装使用 Modrinth API，面向 Fabric Loader。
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
            die "没有找到图形对话框工具。请安装 zenity（推荐）、yad 或 kdialog 之一，或使用 --backend tui 运行终端界面。"
        fi
        die "找不到指定的界面后端: $BACKEND_ARG"
    fi
    if [[ $GUI_BACKEND == tui ]]; then
        if [[ ! -t 0 && ! -r /dev/tty ]]; then
            die "当前环境没有可用终端。请安装 zenity/yad/kdialog 后重试。"
        fi
        printf '%s\n' "未找到图形对话框工具，已切换到终端界面。安装 zenity 后可获得完整图形界面。" >&2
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

cli_fabric() {
    local mc=${1:-} loader=${2:-} tmp id result_file
    [[ -n $mc ]] || die "fabric 需要 Minecraft 版本号，例如: fabric 1.21.4"
    valid_version_id "$mc" || die "非法 Minecraft 版本号: $mc"
    setup_backend_for_cli

    if [[ ! -f "$VERSIONS_DIR/$mc/$mc.json" ]]; then
        printf '尚未安装原版 Minecraft %s，先下载原版...\n' "$mc"
        if ! run_task "安装 Minecraft $mc" task_install_version "$mc"; then
            printf '原版安装失败，详见: %s\n' "$LATEST_TASK_LOG" >&2
            return 1
        fi
    fi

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
    local action=${1:-} project mc version tmp query
    shift || true
    setup_backend_for_cli
    case $action in
        search)
            mc=${1:-}
            shift || true
            [[ -n $mc ]] || die "用法: mods search <MC版本> <关键词...>"
            valid_version_id "$mc" || die "非法 Minecraft 版本号: $mc"
            query="$*"
            tmp="$CACHE_DIR/.mod-search-cli.$$.json"
            if ! modrinth_search "$query" "$mc" "fabric" "$tmp" 20; then
                rm -f -- "$tmp"
                printf '搜索失败\n' >&2
                return 1
            fi
            if [[ $(json_len /hits) == 0 ]]; then
                printf '没有找到兼容 Minecraft %s / Fabric 的 Mod。\n' "$mc"
            else
                printf '项目ID\t名称\t作者\t下载量\t简介\n'
                modrinth_search_rows
            fi
            rm -f -- "$tmp"
            ;;
        install)
            project=${1:-}
            mc=${2:-}
            version=${3:-}
            [[ -n $project && -n $mc ]] || die "用法: mods install <项目ID或slug> <MC版本> [版本ID]"
            [[ $project =~ ^[A-Za-z0-9._-]+$ ]] || die "非法 Modrinth 项目 ID: $project"
            valid_version_id "$mc" || die "非法 Minecraft 版本号: $mc"
            if ! run_task "安装 Mod $project" task_modrinth_install "$project" "$mc" "fabric" "$version"; then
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
            die "用法: mods search|install|list ..."
            ;;
    esac
}

cli_status() {
    local id current mods_count
    current=${CFG_SELECTED_VERSION:-未选择}
    printf '账号（离线）: %s\n' "$CFG_USERNAME"
    printf '内存: %s MB\n' "$CFG_MEMORY"
    printf 'Java: %s\n' "$CFG_JAVA"
    printf '并发下载数: %s\n' "$CFG_THREADS"
    printf '数据目录: %s\n' "$DATA_ROOT"
    printf '游戏目录: %s\n' "$GAME_DIR"
    printf '当前版本: %s\n' "$current"
    printf '已安装版本:\n'
    while IFS= read -r id; do
        [[ -n $id ]] || continue
        if is_fabric_version "$id"; then
            printf '  - %s (Fabric)\n' "$id"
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
    if ! have curl && ! have wget; then
        die "缺少下载工具：请安装 curl 或 wget"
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
