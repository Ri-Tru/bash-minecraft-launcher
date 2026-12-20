#!/usr/bin/env bash
# ui.sh - 启动器界面
#
# 主界面与二级页面优先使用本地 Tcl/Tk 绘制；Tk 不可用时回退到系统对话框工具或终端。

UI_FORMS_MODE=0
UI_TK_DIALOGS=0
UI_TK_HANDOFF=0
UI_EXIT_LAUNCHER=0
UI_FIELDS=()
DASH_LABELS=()
DASH_IDS=()
declare -gA DASH_MAP=()

# ---------------------------------------------------------------------------
# 通用小工具
# ---------------------------------------------------------------------------

ui_version_type_label() {
    case ${1:-} in
        release)   printf '正式版' ;;
        snapshot)  printf '快照' ;;
        old_beta)  printf '旧 Beta' ;;
        old_alpha) printf '旧 Alpha' ;;
        *)         printf '%s' "${1:--}" ;;
    esac
}

ui_version_installed() {
    local id=${1:-}
    valid_version_id "$id" || return 1
    [[ -f "$VERSIONS_DIR/$id/$id.json" ]]
}

_ui_trim() {
    local s=${1:-}
    s=${s#"${s%%[![:space:]]*}"}
    s=${s%"${s##*[![:space:]]}"}
    printf '%s' "$s"
}

# 表单输出以单元分隔符（0x1f）分隔字段；末尾空字段需要补齐。
ui_parse_fields() {
    local count=$1
    UI_FIELDS=()
    IFS=$'\x1f' read -r -a UI_FIELDS <<<"${2:-}"
    while (( ${#UI_FIELDS[@]} < count )); do
        UI_FIELDS+=("")
    done
}

# 显示任务失败原因和最近的任务日志
ui_task_error() {
    local title=$1 message=$2 detail=""
    if [[ -f $LATEST_TASK_LOG ]]; then
        detail=$(tail -n 24 -- "$LATEST_TASK_LOG" 2>/dev/null)
    fi
    gui_error "$title" "$message"$'\n\n'"${detail:-（没有可显示的任务日志）}"
}

# 显示主日志末尾，用于没有经过 run_task 的请求失败
ui_main_error() {
    local title=$1 message=$2 detail=""
    if [[ -f $MAIN_LOG ]]; then
        detail=$(tail -n 12 -- "$MAIN_LOG" 2>/dev/null)
    fi
    gui_error "$title" "$message"$'\n\n'"${detail:-}"
}

# ---------------------------------------------------------------------------
# 版本显示与选择
# ---------------------------------------------------------------------------

ui_version_label() {
    local id=${1:-} base
    if is_fabric_version "$id"; then
        base=$(version_base "$id" 2>/dev/null || true)
        printf '%s（Fabric MC %s）' "$id" "${base:-?}"
    else
        printf '%s' "$id"
    fi
}

# 供 CLI 的 launch 命令（省略版本号时）使用。
ui_selected_version_or_empty() {
    if [[ -n ${CFG_SELECTED_VERSION:-} ]] && ui_version_installed "$CFG_SELECTED_VERSION"; then
        printf '%s' "$CFG_SELECTED_VERSION"
        return 0
    fi
    return 1
}

_ui_ui_asset() {
    printf '%s' "$MODULE_DIR/../assets/ui/$1"
}

_ui_loader_icon() {
    case ${1:-vanilla} in
        fabric)   _ui_ui_asset loader_fabric_32.png ;;
        forge)    _ui_ui_asset loader_forge_32.png ;;
        neoforge) _ui_ui_asset loader_neoforge_32.png ;;
        *)        _ui_ui_asset loader_default_32.png ;;
    esac
}

# 构建首页版本列表：当前版本在最前，其余版本随后。
ui_build_version_choices() {
    local id label
    DASH_LABELS=()
    DASH_IDS=()
    DASH_MAP=()

    if [[ -n ${CFG_SELECTED_VERSION:-} ]] && ui_version_installed "$CFG_SELECTED_VERSION"; then
        label=$(ui_version_label "$CFG_SELECTED_VERSION")
        DASH_LABELS+=("$label")
        DASH_IDS+=("$CFG_SELECTED_VERSION")
        DASH_MAP["$label"]=$CFG_SELECTED_VERSION
    fi
    while IFS= read -r id; do
        [[ -n $id ]] || continue
        [[ $id == "${CFG_SELECTED_VERSION:-}" ]] && continue
        label=$(ui_version_label "$id")
        DASH_LABELS+=("$label")
        DASH_IDS+=("$id")
        DASH_MAP["$label"]=$id
    done < <(installed_versions)
}

# 选择要下载/安装或安装 Fabric 的 Minecraft 版本。
# 列表底部提供“手动输入版本号”和“刷新版本清单”，避免为次要功能增加一级菜单。
ui_choose_manifest_version() {
    local title=${1:-选择 Minecraft 版本} rows id type status choice manual map

    while :; do
        if ! manifest_load; then
            ui_main_error "$title" "无法获取 Mojang 版本清单。请检查网络连接。"
            return 1
        fi

        rows=$(manifest_list_versions 100 | while IFS=$'\t' read -r id type; do
            [[ -n $id ]] || continue
            if [[ -f "$VERSIONS_DIR/$id/.complete" ]]; then
                status="已安装"
            elif [[ -f "$VERSIONS_DIR/$id/$id.json" ]]; then
                status="需补全"
            else
                status="未安装"
            fi
            printf '%s\t%s\t%s\n' "$id" "$(ui_version_type_label "$type")" "$status"
        done)
        rows+=$'\n手动输入版本号…\t其他\t较旧或清单之外的版本\n刷新版本清单\t操作\t重新从 Mojang 获取列表'

        map="$CACHE_DIR/.ui-version-icons.$$.$RANDOM.tsv"
        : >"$map" 2>/dev/null || map=""
        if [[ -n $map ]]; then
            while IFS=$'\t' read -r id type status; do
                [[ -n $id ]] || continue
                [[ $id == 手动输入版本号… || $id == 刷新版本清单 ]] && continue
                printf '%s\t%s\n' "$id" "$(_ui_ui_asset loader_default_32.png)" >>"$map"
            done <<<"$rows"
        fi
        if ! choice=$(printf '%s\n' "$rows" | gui_list_icons "${map:--}" "$title" \
            "显示最新 100 个版本。双击版本直接安装；也可以手动输入版本号。" \
            "版本号" "类型" "状态"); then
            [[ -n $map ]] && rm -f -- "$map"
            return 1
        fi
        [[ -n $map ]] && rm -f -- "$map"

        case $choice in
            手动输入版本号…)
                manual=$(gui_input "手动输入版本号" \
                    "输入版本号（例如 1.7.10、1.20.1、26.4.1）：" "") || continue
                manual=${manual//[[:space:]]/}
                [[ -n $manual ]] || continue
                if ! valid_version_id "$manual"; then
                    gui_error "版本号无效" "版本号包含不支持的字符：$manual"
                    continue
                fi
                if [[ -z $(manifest_url_for "$manual" || true) ]]; then
                    gui_error "找不到版本" "Mojang 版本清单中没有版本：$manual"
                    continue
                fi
                printf '%s' "$manual"
                return 0
                ;;
            刷新版本清单)
                if ! ensure_manifest 1; then
                    ui_main_error "$title" "无法刷新 Mojang 版本清单。"
                fi
                continue
                ;;
            "")
                return 1
                ;;
            *)
                printf '%s' "$choice"
                return 0
                ;;
        esac
    done
}

# ---------------------------------------------------------------------------
# 安装与启动
# ---------------------------------------------------------------------------

# 直接安装（或补全）版本并设为当前版本。不再弹确认框和成功提示。
ui_install_version_direct() {
    local id=${1:-}

    valid_version_id "$id" || {
        gui_error "安装失败" "非法版本号：$id"
        return 1
    }
    if [[ ! -f "$VERSIONS_DIR/$id/.complete" ]]; then
        if ! run_task "安装 Minecraft $id" task_install_version "$id"; then
            ui_task_error "安装失败" "Minecraft $id 安装失败。请检查网络或下方日志。"
            return 1
        fi
    fi
    CFG_SELECTED_VERSION=$id
    if ! save_config; then
        gui_error "保存失败" "版本 $id 已就绪，但无法保存配置。"
        return 1
    fi
    return 0
}

ui_download_direct() {
    local id
    id=$(ui_choose_manifest_version "下载 / 安装游戏") || return 0
    ui_install_version_direct "$id" || true
    return 0
}

# 启动指定版本。成功后不弹提示框，由游戏窗口直接反馈。
ui_launch_version() {
    local id=${1:-}

    if ! ui_version_installed "$id"; then
        gui_error "启动失败" "版本 $id 尚未安装。"
        return 1
    fi
    if [[ ${CFG_SELECTED_VERSION:-} != "$id" ]]; then
        CFG_SELECTED_VERSION=$id
        if ! save_config; then
            gui_error "启动失败" "无法保存当前版本设置。"
            return 1
        fi
    fi

    if run_task "启动 Minecraft $id" task_launch "$id"; then
        UI_EXIT_LAUNCHER=1
        _ui_tk_signal_ready
        return 0
    fi
    ui_task_error "启动失败" "Minecraft $id 没有成功启动。\n\n请检查 Java 版本、显卡驱动和下方日志。"
    return 1
}

# 安装 Fabric：选择 Minecraft 版本后自动使用最新稳定版 Loader。
# 如果原版尚未安装，会先下载原版，再安装 Fabric，不再逐项确认。
ui_install_fabric() {
    local mc loader loaders_file id result_file

    mc=$(ui_choose_manifest_version "安装 Fabric") || return 0

    # 先确认该 Minecraft 版本有可用的 Fabric Loader，再开始下载原版。
    loaders_file="$CACHE_DIR/.fabric-loaders-ui.$$.$RANDOM.json"
    if ! fabric_fetch_loaders "$mc" "$loaders_file"; then
        rm -f -- "$loaders_file"
        ui_main_error "安装 Fabric" "无法获取 Minecraft $mc 的 Fabric Loader 列表。"
        return 0
    fi
    if ! loader=$(fabric_choose_loader); then
        rm -f -- "$loaders_file"
        gui_error "安装 Fabric" "Minecraft $mc 没有可用的 Fabric Loader。"
        return 0
    fi
    rm -f -- "$loaders_file"

    if [[ ! -f "$VERSIONS_DIR/$mc/$mc.json" || ! -f "$VERSIONS_DIR/$mc/.complete" ]]; then
        ui_install_version_direct "$mc" || return 0
    fi

    if run_task "安装 Fabric Loader $loader" task_install_fabric "$mc" "$loader"; then
        result_file="$CACHE_DIR/fabric-install-result"
        id=$(cat -- "$result_file" 2>/dev/null || true)
        if [[ -z $id ]] || ! valid_version_id "$id" || ! ui_version_installed "$id"; then
            gui_error "安装 Fabric" "Fabric 安装任务已结束，但没有找到生成的版本。"
            return 0
        fi
        CFG_SELECTED_VERSION=$id
        if ! save_config; then
            gui_error "安装 Fabric" "Fabric 已安装，但无法保存配置。"
        fi
    else
        ui_task_error "安装 Fabric 失败" "无法安装 Fabric Loader $loader（Minecraft $mc）。"
    fi
    return 0
}

ui_install_forge() {
    local mc loader id

    mc=$(ui_choose_manifest_version "安装 Forge") || return 0
    if ! resolve_java_bin; then
        gui_error "安装 Forge" "找不到 Java：${CFG_JAVA:-java}。\n\n请先在设置中填写可用的 Java 路径。"
        return 0
    fi
    if ! loader=$(forge_choose_version "$mc"); then
        ui_main_error "安装 Forge" "无法获取 Minecraft $mc 的 Forge 版本。\n该版本可能还没有 Forge 支持。"
        return 0
    fi

    if [[ ! -f "$VERSIONS_DIR/$mc/$mc.json" || ! -f "$VERSIONS_DIR/$mc/.complete" ]]; then
        ui_install_version_direct "$mc" || return 0
    fi

    if run_task "安装 Forge $loader" task_install_forge "$mc" "$loader"; then
        id=$(forge_version_id "$mc" "$loader")
        if ! ui_version_installed "$id"; then
            gui_error "安装 Forge" "Forge 安装任务已结束，但没有找到生成的版本。"
            return 0
        fi
        CFG_SELECTED_VERSION=$id
        if ! save_config; then
            gui_error "安装 Forge" "Forge 已安装，但无法保存配置。"
        fi
    else
        ui_task_error "安装 Forge 失败" "无法安装 Forge $loader（Minecraft $mc）。"
    fi
    return 0
}

ui_install_neoforge() {
    local mc loader id

    mc=$(ui_choose_manifest_version "安装 NeoForge") || return 0
    if ! resolve_java_bin; then
        gui_error "安装 NeoForge" "找不到 Java：${CFG_JAVA:-java}。\n\n请先在设置中填写可用的 Java 路径。"
        return 0
    fi
    if ! loader=$(neoforge_choose_version "$mc"); then
        ui_main_error "安装 NeoForge" "无法获取 Minecraft $mc 的 NeoForge 版本。\n该版本可能还没有 NeoForge 支持。"
        return 0
    fi

    if [[ ! -f "$VERSIONS_DIR/$mc/$mc.json" || ! -f "$VERSIONS_DIR/$mc/.complete" ]]; then
        ui_install_version_direct "$mc" || return 0
    fi

    if run_task "安装 NeoForge $loader" task_install_neoforge "$mc" "$loader"; then
        id=$(neoforge_version_id "$loader")
        if ! ui_version_installed "$id"; then
            gui_error "安装 NeoForge" "NeoForge 安装任务已结束，但没有找到生成的版本。"
            return 0
        fi
        CFG_SELECTED_VERSION=$id
        if ! save_config; then
            gui_error "安装 NeoForge" "NeoForge 已安装，但无法保存配置。"
        fi
    else
        ui_task_error "安装 NeoForge 失败" "无法安装 NeoForge $loader（Minecraft $mc）。"
    fi
    return 0
}

# 微软账号入口：未登录时开始设备码登录；已登录时退出并切回离线账号。
ui_account_login_flow() {
    local client_id=$1

    if ! have curl; then
        gui_error "微软账号登录" "微软账号登录需要 curl，请先安装 curl。"
        return 0
    fi

    if ! ms_request_device_code "$client_id"; then
        ui_main_error "微软账号登录" "无法开始微软设备码登录。请检查网络和客户端 ID 配置。"
        return 0
    fi
    if have xdg-open && [[ $GUI_BACKEND != tui ]]; then
        xdg-open "$MS_VERIFICATION_URI" >/dev/null 2>&1 &
    fi
    if ! gui_yesno "微软账号登录" \
        "浏览器已打开：$MS_VERIFICATION_URI\n\n请输入代码：$MS_USER_CODE\n\n完成浏览器中的登录后点击“确定”，启动器将等待授权结果。"; then
        return 0
    fi

    if run_task "微软账号登录" task_ms_login_poll \
        "$client_id" "$MS_DEVICE_CODE" "$MS_INTERVAL" "$MS_EXPIRES_IN"; then
        CFG_ACCOUNT_TYPE=microsoft
        if ! save_config; then
            gui_error "保存失败" "微软账号已登录，但无法保存配置。"
        fi
    else
        ui_task_error "微软账号登录失败" "未能完成微软账号登录。"
    fi
    return 0
}

ui_account_tk() {
    local out client_id entry_value new_id account_line

    client_id=$(ms_client_id)
    entry_value=$client_id
    account_line=$(ms_account_display_name)

    if ms_account_valid; then
        while :; do
            if ! out=$(ui_tk_form "账号管理" \
                "当前已登录微软账号：$MS_ACC_NAME\n\n可修改下方 ID；点击“退出微软账号”会先保存它，再切回离线账号。" \
                "退出微软账号" "返回" \
                "微软客户端 ID" "$entry_value"); then
                return 0
            fi
            new_id=$(_ui_trim "$out")
            if [[ -n $new_id ]] && ! valid_uuid "$new_id"; then
                gui_error "微软客户端 ID 无效" "请输入 Azure 应用的客户端 ID（UUID 格式）。"
                entry_value=$new_id
                continue
            fi
            if [[ $new_id != "$client_id" ]]; then
                CFG_MS_CLIENT_ID=$new_id
                if ! save_config; then
                    gui_error "保存失败" "无法保存客户端 ID。"
                    return 0
                fi
            fi
            ms_account_clear
            CFG_ACCOUNT_TYPE=offline
            if ! save_config; then
                gui_error "保存失败" "已退出微软账号，但无法保存配置。"
            fi
            return 0
        done
    fi

    while :; do
        if ! out=$(ui_tk_form "账号管理" \
            "当前账号：$account_line\n\n微软登录需要 Azure 公共客户端 ID（UUID），且须通过 Mojang App ID 审核。本项目不内置。" \
            "微软登录" "返回" \
            "微软客户端 ID" "$entry_value"); then
            return 0
        fi
        new_id=$(_ui_trim "$out")
        if ! valid_uuid "$new_id"; then
            gui_error "微软客户端 ID 无效" "请输入 Azure 应用的客户端 ID（UUID 格式，例如 00000000-0000-0000-0000-000000000000）。"
            entry_value=$new_id
            continue
        fi
        if [[ $new_id != "$client_id" ]]; then
            CFG_MS_CLIENT_ID=$new_id
            if ! save_config; then
                gui_error "保存失败" "无法保存客户端 ID。"
                return 0
            fi
        fi
        break
    done

    CFG_MS_CLIENT_ID=$new_id
    ui_account_login_flow "$new_id"
}

ui_account() {
    local client_id

    if (( UI_TK_DIALOGS )); then
        ui_account_tk
        return 0
    fi

    if ms_account_valid; then
        if gui_yesno "微软账号" "当前已登录微软账号：$MS_ACC_NAME\n\n要退出微软账号并切换为离线账号吗？"; then
            ms_account_clear
            CFG_ACCOUNT_TYPE=offline
            save_config || gui_error "保存失败" "已退出微软账号，但无法保存配置。"
        fi
        return 0
    fi

    client_id=$(ms_client_id)
    if ! valid_uuid "$client_id"; then
        while :; do
            if ! client_id=$(gui_input "账号管理" \
                "微软登录需要 Azure 公共客户端 ID（UUID）。该 ID 必须通过 Mojang App ID 审核。\n请输入客户端 ID（留空返回）：" \
                "$client_id"); then
                return 0
            fi
            client_id=$(_ui_trim "$client_id")
            if valid_uuid "$client_id"; then
                break
            fi
            if [[ -z $client_id ]]; then
                return 0
            fi
            gui_error "微软客户端 ID 无效" "请输入 Azure 应用的客户端 ID（UUID 格式）。"
        done
        CFG_MS_CLIENT_ID=$client_id
        if ! save_config; then
            gui_error "保存失败" "无法保存客户端 ID。"
            return 0
        fi
    fi

    ui_account_login_flow "$client_id"
}

# ---------------------------------------------------------------------------
# 首次设置
# ---------------------------------------------------------------------------

ui_first_run_zenity() {
    local out rc value

    out=$(zenity --forms --title="首次设置 - $APP_NAME" \
        --text=$'欢迎使用 Bash Minecraft Launcher。\n\n请设置离线用户名和游戏内存；微软账号可在进入主界面后通过“微软账号”登录。\n留空将使用 Player 和 2048 MB。' \
        --add-entry="离线用户名（留空使用 Player）" \
        --add-entry="内存 MB（留空使用 2048）" \
        --separator=$'\x1f' --ok-label="开始使用" --cancel-label="跳过" \
        --width=540 2>/dev/null)
    rc=$?

    if (( rc == 0 )); then
        ui_parse_fields 2 "$out"
        value=$(_ui_trim "${UI_FIELDS[0]}")
        if [[ -n $value ]]; then
            if valid_username "$value"; then
                CFG_USERNAME=$value
            else
                gui_error "用户名无效" "用户名只能包含字母、数字和下划线，长度 1-16。已保留原用户名：$CFG_USERNAME"
            fi
        fi
        value=$(_ui_trim "${UI_FIELDS[1]}")
        if [[ -n $value ]]; then
            if [[ $value =~ ^[0-9]+$ ]] && (( value >= 512 && value <= 65536 )); then
                CFG_MEMORY=$value
            else
                gui_error "内存值无效" "请输入 512 到 65536 之间的整数。已保留原设置：$CFG_MEMORY MB"
            fi
        fi
    fi

    CFG_SETUP_DONE=1
    save_config || gui_error "保存失败" "无法保存配置到：$CONFIG_FILE"
    return 0
}

ui_first_run_fallback() {
    local value

    if value=$(gui_input "首次设置" "离线用户名（1-16 位字母、数字或下划线）：" "$CFG_USERNAME"); then
        value=$(_ui_trim "$value")
        if valid_username "$value"; then
            CFG_USERNAME=$value
        else
            gui_error "用户名无效" "用户名只能包含字母、数字和下划线，长度 1-16。已保留原用户名：$CFG_USERNAME"
        fi
    fi
    if value=$(gui_input "首次设置" "游戏内存（MB，512-65536）：" "$CFG_MEMORY"); then
        value=$(_ui_trim "$value")
        if [[ $value =~ ^[0-9]+$ ]] && (( value >= 512 && value <= 65536 )); then
            CFG_MEMORY=$value
        else
            gui_error "内存值无效" "请输入 512 到 65536 之间的整数。已保留原设置：$CFG_MEMORY MB"
        fi
    fi

    CFG_SETUP_DONE=1
    save_config || gui_error "保存失败" "无法保存配置到：$CONFIG_FILE"
    return 0
}

ui_first_run_tk() {
    local out value

    if out=$(ui_tk_form "首次设置" \
        "欢迎使用 Bash Minecraft Launcher。\n\n设置离线用户名和游戏内存；微软账号可在进入主界面后登录。" \
        "开始使用" "跳过" \
        "离线用户名" "$CFG_USERNAME" \
        "内存（MB）" "$CFG_MEMORY"); then
        ui_parse_fields 2 "$out"
        value=$(_ui_trim "${UI_FIELDS[0]}"); [[ -n $value ]] || value=$CFG_USERNAME
        if valid_username "$value"; then
            CFG_USERNAME=$value
        else
            gui_error "用户名无效" "用户名只能包含字母、数字和下划线，长度 1-16。已保留原用户名：$CFG_USERNAME"
        fi
        value=$(_ui_trim "${UI_FIELDS[1]}"); [[ -n $value ]] || value=$CFG_MEMORY
        if [[ $value =~ ^[0-9]+$ ]] && (( value >= 512 && value <= 65536 )); then
            CFG_MEMORY=$value
        else
            gui_error "内存值无效" "请输入 512 到 65536 之间的整数。已保留原设置：$CFG_MEMORY MB"
        fi
    fi

    CFG_SETUP_DONE=1
    save_config || gui_error "保存失败" "无法保存配置到：$CONFIG_FILE"
    return 0
}

ui_first_run() {
    if [[ $CFG_SETUP_DONE == 1 ]]; then
        return 0
    fi
    if (( UI_TK_DIALOGS )); then
        ui_first_run_tk
        return 0
    fi
    if (( UI_FORMS_MODE )); then
        ui_first_run_zenity
    else
        ui_first_run_fallback
    fi
}

# ---------------------------------------------------------------------------
# 设置
# ---------------------------------------------------------------------------

_ui_java_ok() {
    local candidate=${1:-}
    if [[ $candidate == */* ]]; then
        [[ -x $candidate ]] || return 1
        java_major_of "$candidate" >/dev/null 2>&1
    else
        command -v "$candidate" >/dev/null 2>&1
    fi
}

_ui_game_dir_ok() {
    local dir=${1:-}
    [[ $dir == /* ]] || return 1
    [[ ! -e $dir || -d $dir ]] || return 1
    mkdir -p -- "$dir" 2>/dev/null
}

# 校验通过后统一写入配置。
_ui_commit_settings() {
    local new_user=$1 new_mem=$2 new_java=$3 new_dir=$4 new_threads=$5 new_ms_client=$6

    if [[ $new_user == "$CFG_USERNAME" && $new_mem == "$CFG_MEMORY" &&
          $new_java == "$CFG_JAVA" && $new_dir == "$CFG_GAME_DIR" &&
          $new_threads == "$CFG_THREADS" && $new_ms_client == "$CFG_MS_CLIENT_ID" ]]; then
        return 0
    fi

    CFG_USERNAME=$new_user
    CFG_MEMORY=$new_mem
    CFG_JAVA=$new_java
    CFG_THREADS=$new_threads
    CFG_MS_CLIENT_ID=$new_ms_client
    if [[ $new_dir != "$CFG_GAME_DIR" ]]; then
        CFG_GAME_DIR=$new_dir
        set_default_paths
        ensure_dirs || true
        if [[ -n ${CFG_SELECTED_VERSION:-} ]] && ! ui_version_installed "$CFG_SELECTED_VERSION"; then
            CFG_SELECTED_VERSION=""
        fi
    fi
    if ! save_config; then
        gui_error "保存失败" "无法保存配置到：$CONFIG_FILE\n请检查目录权限。"
        return 1
    fi
    return 0
}

ui_settings_zenity() {
    local text out rc
    local new_user new_mem new_java new_dir new_threads new_ms_client

    text="当前设置"$'\n'"账号：$(ms_account_display_name)"$'\n'"用户名（离线）：$CFG_USERNAME"$'\n'"内存：$CFG_MEMORY MB"$'\n'"Java：$CFG_JAVA"$'\n'"游戏目录：$CFG_GAME_DIR"$'\n'"并发下载数：$CFG_THREADS"$'\n'"微软客户端 ID：${CFG_MS_CLIENT_ID:-未设置}"$'\n\n'"只填写要修改的项目，留空表示保持不变。"

    out=$(zenity --forms --title="设置 - $APP_NAME" --text="$text" \
        --add-entry="新用户名（留空不变）" \
        --add-entry="新内存 MB（留空不变）" \
        --add-entry="新 Java 路径（留空不变）" \
        --add-entry="新游戏目录（留空不变）" \
        --add-entry="新并发下载数（留空不变）" \
        --add-entry="新微软客户端 ID（留空不变）" \
        --separator=$'\x1f' --ok-label="保存" --cancel-label="取消" \
        --width=760 2>/dev/null)
    rc=$?
    (( rc == 0 )) || return 0

    ui_parse_fields 6 "$out"
    new_user=$(_ui_trim "${UI_FIELDS[0]}");   [[ -n $new_user ]] || new_user=$CFG_USERNAME
    new_mem=$(_ui_trim "${UI_FIELDS[1]}");     [[ -n $new_mem ]] || new_mem=$CFG_MEMORY
    new_java=$(_ui_trim "${UI_FIELDS[2]}");    [[ -n $new_java ]] || new_java=$CFG_JAVA
    new_dir=$(_ui_trim "${UI_FIELDS[3]}");     [[ -n $new_dir ]] || new_dir=$CFG_GAME_DIR
    new_threads=$(_ui_trim "${UI_FIELDS[4]}"); [[ -n $new_threads ]] || new_threads=$CFG_THREADS
    new_ms_client=$(_ui_trim "${UI_FIELDS[5]}"); [[ -n $new_ms_client ]] || new_ms_client=$CFG_MS_CLIENT_ID

    if [[ $new_user != "$CFG_USERNAME" ]] && ! valid_username "$new_user"; then
        gui_error "用户名无效" "用户名只能包含字母、数字和下划线，长度 1-16。"
        return 0
    fi
    if [[ $new_mem != "$CFG_MEMORY" ]] &&
       { ! [[ $new_mem =~ ^[0-9]+$ ]] || (( new_mem < 512 || new_mem > 65536 )); }; then
        gui_error "内存值无效" "请输入 512 到 65536 之间的整数。"
        return 0
    fi
    if [[ $new_java != "$CFG_JAVA" ]] && ! _ui_java_ok "$new_java"; then
        gui_error "Java 路径无效" "无法运行或识别该 Java：$new_java"
        return 0
    fi
    if [[ $new_dir != "$CFG_GAME_DIR" ]] && ! _ui_game_dir_ok "$new_dir"; then
        gui_error "游戏目录无效" "请输入一个可创建/可访问的绝对路径：\n$new_dir"
        return 0
    fi
    if [[ $new_threads != "$CFG_THREADS" ]] &&
       { ! [[ $new_threads =~ ^[0-9]+$ ]] || (( new_threads < 1 || new_threads > 16 )); }; then
        gui_error "并发数无效" "请输入 1 到 16 之间的整数。"
        return 0
    fi
    if [[ $new_ms_client != "$CFG_MS_CLIENT_ID" ]] && ! valid_uuid "$new_ms_client"; then
        gui_error "微软客户端 ID 无效" "请输入 Azure 应用的客户端 ID（UUID 格式，例如 00000000-0000-0000-0000-000000000000）。"
        return 0
    fi

    _ui_commit_settings "$new_user" "$new_mem" "$new_java" "$new_dir" "$new_threads" "$new_ms_client"
    return 0
}

ui_settings_fallback() {
    local value
    local new_user new_mem new_java new_dir new_threads new_ms_client

    value=$(gui_input "设置 - 用户名" "离线用户名（1-16 位字母、数字或下划线）：" "$CFG_USERNAME") || return 0
    new_user=$(_ui_trim "$value"); [[ -n $new_user ]] || new_user=$CFG_USERNAME
    if [[ $new_user != "$CFG_USERNAME" ]] && ! valid_username "$new_user"; then
        gui_error "用户名无效" "用户名只能包含字母、数字和下划线，长度 1-16。"
        return 0
    fi

    value=$(gui_input "设置 - 内存" "游戏内存（MB，512-65536）：" "$CFG_MEMORY") || return 0
    new_mem=$(_ui_trim "$value"); [[ -n $new_mem ]] || new_mem=$CFG_MEMORY
    if [[ $new_mem != "$CFG_MEMORY" ]] &&
       { ! [[ $new_mem =~ ^[0-9]+$ ]] || (( new_mem < 512 || new_mem > 65536 )); }; then
        gui_error "内存值无效" "请输入 512 到 65536 之间的整数。"
        return 0
    fi

    value=$(gui_input "设置 - Java 路径" "Java 可执行文件路径（留空保持当前）：" "$CFG_JAVA") || return 0
    new_java=$(_ui_trim "$value"); [[ -n $new_java ]] || new_java=$CFG_JAVA
    if [[ $new_java != "$CFG_JAVA" ]] && ! _ui_java_ok "$new_java"; then
        gui_error "Java 路径无效" "无法运行或识别该 Java：$new_java"
        return 0
    fi

    value=$(gui_input "设置 - 游戏目录" "游戏目录（绝对路径，留空保持当前）：" "$CFG_GAME_DIR") || return 0
    new_dir=$(_ui_trim "$value"); [[ -n $new_dir ]] || new_dir=$CFG_GAME_DIR
    if [[ $new_dir != "$CFG_GAME_DIR" ]] && ! _ui_game_dir_ok "$new_dir"; then
        gui_error "游戏目录无效" "请输入一个可创建/可访问的绝对路径：\n$new_dir"
        return 0
    fi

    value=$(gui_input "设置 - 并发下载数" "并发下载数（1-16，留空保持当前）：" "$CFG_THREADS") || return 0
    new_threads=$(_ui_trim "$value"); [[ -n $new_threads ]] || new_threads=$CFG_THREADS
    if [[ $new_threads != "$CFG_THREADS" ]] &&
       { ! [[ $new_threads =~ ^[0-9]+$ ]] || (( new_threads < 1 || new_threads > 16 )); }; then
        gui_error "并发数无效" "请输入 1 到 16 之间的整数。"
        return 0
    fi

    value=$(gui_input "设置 - 微软客户端 ID" "微软客户端 ID（Azure 应用 UUID，留空保持当前）：" "$CFG_MS_CLIENT_ID") || return 0
    new_ms_client=$(_ui_trim "$value"); [[ -n $new_ms_client ]] || new_ms_client=$CFG_MS_CLIENT_ID
    if [[ $new_ms_client != "$CFG_MS_CLIENT_ID" ]] && ! valid_uuid "$new_ms_client"; then
        gui_error "微软客户端 ID 无效" "请输入 Azure 应用的客户端 ID（UUID 格式）。"
        return 0
    fi

    _ui_commit_settings "$new_user" "$new_mem" "$new_java" "$new_dir" "$new_threads" "$new_ms_client"
    return 0
}

ui_settings_tk() {
    local out
    local new_user new_mem new_java new_dir new_threads new_ms_client

    if ! out=$(ui_tk_form "设置" "修改下面的设置后点击“保存”；留空会保持当前值。" "保存" "取消" \
        "离线用户名" "$CFG_USERNAME" \
        "内存（MB）" "$CFG_MEMORY" \
        "Java 路径" "$CFG_JAVA" \
        "游戏目录" "$CFG_GAME_DIR" \
        "并发下载数" "$CFG_THREADS" \
        "微软客户端 ID" "$CFG_MS_CLIENT_ID"); then
        return 0
    fi
    ui_parse_fields 6 "$out"
    new_user=$(_ui_trim "${UI_FIELDS[0]}");   [[ -n $new_user ]] || new_user=$CFG_USERNAME
    new_mem=$(_ui_trim "${UI_FIELDS[1]}");     [[ -n $new_mem ]] || new_mem=$CFG_MEMORY
    new_java=$(_ui_trim "${UI_FIELDS[2]}");    [[ -n $new_java ]] || new_java=$CFG_JAVA
    new_dir=$(_ui_trim "${UI_FIELDS[3]}");     [[ -n $new_dir ]] || new_dir=$CFG_GAME_DIR
    new_threads=$(_ui_trim "${UI_FIELDS[4]}"); [[ -n $new_threads ]] || new_threads=$CFG_THREADS
    new_ms_client=$(_ui_trim "${UI_FIELDS[5]}"); [[ -n $new_ms_client ]] || new_ms_client=$CFG_MS_CLIENT_ID

    if [[ $new_user != "$CFG_USERNAME" ]] && ! valid_username "$new_user"; then
        gui_error "用户名无效" "用户名只能包含字母、数字和下划线，长度 1-16。"
        return 0
    fi
    if [[ $new_mem != "$CFG_MEMORY" ]] &&
       { ! [[ $new_mem =~ ^[0-9]+$ ]] || (( new_mem < 512 || new_mem > 65536 )); }; then
        gui_error "内存值无效" "请输入 512 到 65536 之间的整数。"
        return 0
    fi
    if [[ $new_java != "$CFG_JAVA" ]] && ! _ui_java_ok "$new_java"; then
        gui_error "Java 路径无效" "无法运行或识别该 Java：$new_java"
        return 0
    fi
    if [[ $new_dir != "$CFG_GAME_DIR" ]] && ! _ui_game_dir_ok "$new_dir"; then
        gui_error "游戏目录无效" "请输入一个可创建/可访问的绝对路径：\n$new_dir"
        return 0
    fi
    if [[ $new_threads != "$CFG_THREADS" ]] &&
       { ! [[ $new_threads =~ ^[0-9]+$ ]] || (( new_threads < 1 || new_threads > 16 )); }; then
        gui_error "并发数无效" "请输入 1 到 16 之间的整数。"
        return 0
    fi
    if [[ $new_ms_client != "$CFG_MS_CLIENT_ID" ]] && ! valid_uuid "$new_ms_client"; then
        gui_error "微软客户端 ID 无效" "请输入 Azure 应用的客户端 ID（UUID 格式，例如 00000000-0000-0000-0000-000000000000）。"
        return 0
    fi

    _ui_commit_settings "$new_user" "$new_mem" "$new_java" "$new_dir" "$new_threads" "$new_ms_client"
    return 0
}

ui_settings() {
    if (( UI_TK_DIALOGS )); then
        ui_settings_tk
        return 0
    fi
    if (( UI_FORMS_MODE )); then
        ui_settings_zenity
    else
        ui_settings_fallback
    fi
}

# ---------------------------------------------------------------------------
# Mod
# ---------------------------------------------------------------------------

ui_loader_label() {
    case ${1:-} in
        fabric)  printf 'Fabric' ;;
        forge)   printf 'Forge' ;;
        neoforge) printf 'NeoForge' ;;
        *)       printf '原版' ;;
    esac
}

# 选择 Mod 安装上下文，输出 "<版本>\t<加载器>\t<Minecraft版本>"。
ui_mods_pick_context() {
    local target="" loader="" mc="" rows="" id l base map

    if [[ -n ${CFG_SELECTED_VERSION:-} ]] && ui_version_installed "$CFG_SELECTED_VERSION"; then
        l=$(version_loader "$CFG_SELECTED_VERSION")
        if [[ $l != vanilla ]]; then
            mc=$(version_base "$CFG_SELECTED_VERSION" 2>/dev/null || true)
            if [[ -n $mc ]]; then
                printf '%s\t%s\t%s' "$CFG_SELECTED_VERSION" "$l" "$mc"
                return 0
            fi
        fi
    fi

    rows=$(while IFS= read -r id; do
        [[ -n $id ]] || continue
        l=$(version_loader "$id")
        [[ $l == vanilla ]] && continue
        base=$(version_base "$id" 2>/dev/null || true)
        [[ -n $base ]] || continue
        printf '%s\t%s\t%s\n' "$id" "$(ui_loader_label "$l")" "$base"
    done < <(installed_versions))
    if [[ -z $rows ]]; then
        gui_info "安装 Mod" "还没有安装任何 Fabric、Forge 或 NeoForge 版本。\n\n请先从主界面安装一个加载器版本。"
        return 1
    fi
    map="$CACHE_DIR/.ui-mod-context-icons.$$.$RANDOM.tsv"
    : >"$map" 2>/dev/null || map=""
    if [[ -n $map ]]; then
        while IFS=$'\t' read -r id l base; do
            [[ -n $id && -n $l ]] || continue
            printf '%s\t%s\n' "$id" "$(_ui_loader_icon "$l")" >>"$map"
        done <<<"$rows"
    fi
    if ! target=$(printf '%s\n' "$rows" | gui_list_icons "${map:--}" "选择 Mod 加载器版本" \
        "当前选择的版本不是 Fabric、Forge 或 NeoForge。\n双击选择用于确定 Mod 兼容性的版本（Mod 会安装到共享的 mods 目录）：" \
        "版本" "加载器" "Minecraft"); then
        [[ -n $map ]] && rm -f -- "$map"
        return 1
    fi
    [[ -n $map ]] && rm -f -- "$map"
    l=$(version_loader "$target") || return 1
    mc=$(version_base "$target" 2>/dev/null || true)
    [[ -n $mc && $l != vanilla ]] || return 1
    printf '%s\t%s\t%s' "$target" "$l" "$mc"
    return 0
}

ui_mod_install_run() {
    local project=$1 mc=$2 loader=${3:-fabric} version=${4:-}
    if ! run_task "安装 Mod $project" task_modrinth_install "$project" "$mc" "$loader" "$version"; then
        ui_task_error "Mod 安装失败" "项目 $project 安装失败。"
    fi
    return 0
}

# 搜索 Mod 并直接安装与当前版本兼容的最新版本（以及必需依赖）。
ui_mods_search_install() {
    local mc=$1 loader=${2:-fabric} query tmp project n label

    label=$(ui_loader_label "$loader")
    query=$(gui_input "安装 Mod" "输入 Modrinth 搜索关键词（留空浏览热门 Mod）：" "") || return 0
    tmp="$CACHE_DIR/.mod-search-ui.$$.$RANDOM.json"
    if ! modrinth_search "$query" "$mc" "$loader" "$tmp" 20; then
        rm -f -- "$tmp"
        ui_main_error "搜索失败" "无法从 Modrinth 搜索 Mod。请检查网络连接。"
        return 0
    fi
    n=$(json_len /hits) || n=0
    if (( n == 0 )); then
        rm -f -- "$tmp"
        gui_info "没有结果" "没有找到兼容 Minecraft $mc / $label 的 Mod。"
        return 0
    fi
    if ! project=$(modrinth_search_rows | gui_list "安装 Mod - 搜索结果" \
        "Minecraft $mc · $label · 共 $n 条结果\n双击一个 Mod，将自动安装最新兼容版本及必需依赖。" \
        "项目 ID" "名称" "作者" "下载量" "简介"); then
        rm -f -- "$tmp"
        return 0
    fi
    rm -f -- "$tmp"
    ui_mod_install_run "$project" "$mc" "$loader"
    return 0
}

ui_mods_install_direct() {
    local ctx target loader mc
    ctx=$(ui_mods_pick_context) || return 0
    IFS=$'\t' read -r target loader mc <<<"$ctx"
    if [[ -z $loader || -z $mc ]]; then
        gui_error "安装 Mod" "无法确定可用的加载器版本。"
        return 0
    fi
    ui_mods_search_install "$mc" "$loader"
    return 0
}

ui_mods_install_local() {
    local ctx target loader mc file base label
    ctx=$(ui_mods_pick_context) || return 0
    IFS=$'\t' read -r target loader mc <<<"$ctx"
    if [[ -z $loader ]]; then
        gui_error "本地安装 Mod" "无法确定 Mod 加载器版本。"
        return 0
    fi
    label=$(ui_loader_label "$loader")

    file=$(gui_file_open "本地安装 Mod" "${HOME}/Downloads") || return 0
    [[ -n $file ]] || return 0
    base=$(sanitize_filename "$file") || {
        gui_error "无法安装" "文件名无效：$file"
        return 0
    }
    if [[ -e "$MODS_DIR/$base" ]]; then
        gui_yesno "覆盖 Mod" "mods 目录中已存在 $base。\n\n要覆盖它吗？" || return 0
    fi
    if ! run_task "安装本地 Mod" task_mods_install_local "$file" "$loader"; then
        ui_task_error "Mod 安装失败" "无法安装本地 Mod：$base\n\n请确认它是 $label Mod。"
    fi
    return 0
}

ui_mods_manage() {
    local rows name file size

    rows=$(while IFS= read -r file; do
        [[ -n $file ]] || continue
        size=$(stat -c %s -- "$MODS_DIR/$file" 2>/dev/null || echo "?")
        printf '%s\t%s\n' "$file" "$size"
    done < <(mods_installed_files))
    if [[ -z $rows ]]; then
        gui_info "管理 Mod" "mods 目录中没有 Mod。\n\n目录：$MODS_DIR"
        return 0
    fi
    name=$(printf '%s\n' "$rows" | gui_list "管理 Mod" \
        "以下为 mods 目录中的 JAR 文件（大小单位：字节）。双击要删除的文件：" "文件名" "大小") || return 0
    [[ -n $name ]] || return 0
    if gui_yesno "删除 Mod" "确定删除 $name 吗？\n\n此操作不可撤销。删除后请重启游戏。"; then
        if ! mods_remove_file "$name"; then
            gui_error "删除失败" "无法删除 $name。请检查文件权限。"
        fi
    fi
    return 0
}

# ---------------------------------------------------------------------------
# 日志
# ---------------------------------------------------------------------------

ui_logs() {
    local choice

    choice=$(printf '%s\n' \
        $'最近任务日志\t' \
        $'最近游戏日志\t' \
        $'启动器日志\t' \
        $'打开日志目录\t' \
        $'返回\t' |
        gui_list "日志" "日志目录：$LOG_DIR" "操作" "说明") || return 0
    case $choice in
        最近任务日志) gui_text "最近任务日志" "$LATEST_TASK_LOG" ;;
        最近游戏日志) gui_text "最近游戏日志" "$LATEST_GAME_LOG" ;;
        启动器日志) gui_text "启动器日志" "$MAIN_LOG" ;;
        打开日志目录)
            if have xdg-open && [[ $GUI_BACKEND != tui ]]; then
                xdg-open "$LOG_DIR" >/dev/null 2>&1 &
            elif have open && [[ $GUI_BACKEND != tui ]]; then
                open "$LOG_DIR" >/dev/null 2>&1 &
            else
                gui_info "日志目录" "$LOG_DIR"
            fi
            ;;
        *) ;;
    esac
    return 0
}

# ---------------------------------------------------------------------------
# 主界面
# ---------------------------------------------------------------------------

# 游戏实例管理：启动已安装版本，下载/补全版本，安装加载器，查看日志。
ui_game_instances() {
    local rows choice i id label map loader

    while :; do
        ui_build_version_choices
        rows=""
        map="$CACHE_DIR/.ui-instance-icons.$$.$RANDOM.tsv"
        : >"$map" 2>/dev/null || map=""
        for ((i = 0; i < ${#DASH_LABELS[@]}; i++)); do
            if [[ -n $map ]]; then
                loader=$(version_loader "${DASH_IDS[$i]}" 2>/dev/null || true)
                printf '启动游戏：%s\t%s\n' "${DASH_LABELS[$i]}" "$(_ui_loader_icon "$loader")" >>"$map"
            fi
            if [[ ${DASH_IDS[$i]} == "${CFG_SELECTED_VERSION:-}" ]]; then
                rows+="启动游戏：${DASH_LABELS[$i]}"$'\t'"当前版本 · 点击启动"$'\n'
            else
                rows+="启动游戏：${DASH_LABELS[$i]}"$'\t'"点击启动"$'\n'
            fi
        done

        if (( ${#DASH_LABELS[@]} == 0 )); then
            rows+="下载/安装游戏"$'\t'"还没有安装游戏，先下载一个版本"$'\n'
        else
            rows+="下载/安装游戏"$'\t'"从 Mojang 下载版本、补全文件或切换版本"$'\n'
        fi
        rows+="安装Fabric"$'\t'"自动使用最新稳定版 Loader"$'\n'
        rows+="安装Forge"$'\t'"自动使用最新推荐版 Forge"$'\n'
        rows+="安装NeoForge"$'\t'"自动使用最新 NeoForge（可能为 beta）"$'\n'
        rows+="查看日志"$'\t'"任务、游戏与启动器日志"$'\n'
        rows+="返回主界面"$'\t'"回到主功能菜单"$'\n'
        if [[ -n $map ]]; then
            printf '下载/安装游戏\t%s\n' "$(_ui_ui_asset download_32.png)" >>"$map"
            printf '安装Fabric\t%s\n' "$(_ui_ui_asset loader_fabric_32.png)" >>"$map"
            printf '安装Forge\t%s\n' "$(_ui_ui_asset loader_forge_32.png)" >>"$map"
            printf '安装NeoForge\t%s\n' "$(_ui_ui_asset loader_neoforge_32.png)" >>"$map"
        fi

        if ! choice=$(printf '%s' "$rows" | gui_list_icons "${map:--}" "游戏实例管理" \
            "当前版本：${CFG_SELECTED_VERSION:-未选择}\n双击版本直接启动，或双击操作项打开功能。" \
            "操作" "说明"); then
            [[ -n $map ]] && rm -f -- "$map"
            return 0
        fi
        [[ -n $map ]] && rm -f -- "$map"

        if [[ $choice == 启动游戏：* ]]; then
            label=${choice#启动游戏：}
            id=${DASH_MAP[$label]:-}
            if [[ -n $id ]]; then
                if ui_launch_version "$id"; then
                    return 0
                fi
            fi
            continue
        fi

        case $choice in
            下载/安装游戏) ui_download_direct ;;
            安装Fabric) ui_install_fabric ;;
            安装Forge) ui_install_forge ;;
            安装NeoForge) ui_install_neoforge ;;
            查看日志) ui_logs ;;
            返回主界面|"") return 0 ;;
            *) ;;
        esac
    done
}

# 资源管理：目前包含 Modrinth Mod 与本地 Mod 安装、管理。
ui_resources() {
    local choice

    while :; do
        if ! choice=$(gui_buttons "资源管理" \
            "管理 Mod（搜索安装、本地安装、查看或删除）；资源包和光影文件可在游戏目录中手动管理。\n\n当前版本：${CFG_SELECTED_VERSION:-未选择}" \
            "搜索安装Mod" "本地安装Mod" "管理Mod" "返回"); then
            return 0
        fi
        case $choice in
            搜索安装Mod) ui_mods_install_direct ;;
            本地安装Mod) ui_mods_install_local ;;
            管理Mod) ui_mods_manage ;;
            返回|"") return 0 ;;
            *) ;;
        esac
    done
}

_ui_tk_root() {
    if [[ -n ${MC_LAUNCHER_UI_DEPS:-} ]]; then
        printf '%s' "$MC_LAUNCHER_UI_DEPS"
    else
        printf '%s' "$MODULE_DIR/../.ui-deps"
    fi
}

_ui_tk_wish() {
    local root
    root="$(_ui_tk_root)/tcltk"
    if [[ -x "$root/usr/bin/wish8.6" && -f "$root/usr/lib/libtk8.6.so" ]]; then
        printf '%s' "$root/usr/bin/wish8.6"
        return 0
    fi
    command -v wish8.6 2>/dev/null || command -v wish 2>/dev/null
}

_ui_tk_runtime_available() {
    [[ -n ${DISPLAY:-} ]] || return 1
    [[ -f "$MODULE_DIR/ui_main.tcl" ]] || return 1
    [[ -f "$MODULE_DIR/ui_dialog.tcl" ]] || return 1
    _ui_tk_wish >/dev/null 2>&1
}

ui_tk_available() {
    [[ ${GUI_BACKEND:-tui} != tui ]] || return 1
    _ui_tk_runtime_available
}

_ui_fontconfig_file() {
    local dir=${MODULE_DIR:-}/../assets file=${DATA_ROOT:-}/cache/ui-fontconfig.conf
    [[ -n ${MODULE_DIR:-} && -n ${DATA_ROOT:-} && -f "$dir/unifont-18.0.02.otf" ]] || return 1
    dir=${dir//&/&amp;}
    dir=${dir//</&lt;}
    dir=${dir//>/&gt;}
    mkdir -p -- "$(dirname -- "$file")" 2>/dev/null || return 1
    {
        printf '%s\n' '<?xml version="1.0"?>'
        printf '%s\n' '<!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">'
        printf '%s\n' '<fontconfig>'
        printf '%s\n' '  <include ignore_missing="yes">/etc/fonts/fonts.conf</include>'
        printf '  <dir>%s</dir>\n' "$dir"
        printf '%s\n' '</fontconfig>'
    } >"$file" 2>/dev/null || return 1
    printf '%s' "$file"
}

_ui_tk_exec() {
    local script=$1
    shift
    local root wish fc
    root="$(_ui_tk_root)/tcltk"
    wish=$(_ui_tk_wish) || return 1
    if fc=$(_ui_fontconfig_file); then
        :
    else
        fc=""
    fi
    (
        if [[ -n $fc ]]; then export FONTCONFIG_FILE="$fc"; fi
        if [[ -n ${CACHE_DIR:-} ]]; then
            mkdir -p -- "$CACHE_DIR" 2>/dev/null || true
            export UI_WINDOW_STATE_FILE="$CACHE_DIR/ui-window.pos"
            if (( ${UI_TK_HANDOFF:-0} )); then
                export UI_WINDOW_READY_FILE="$CACHE_DIR/ui-handoff.ready"
            fi
        fi
        if [[ $wish == "$root/usr/bin/wish8.6" ]]; then
            export LD_LIBRARY_PATH="$root/usr/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
            export TCL_LIBRARY="$root/usr/lib/tcl8.6"
            export TK_LIBRARY="$root/usr/lib/tk8.6"
        fi
        exec "$wish" "$script" "$@" 2>>"${MAIN_LOG:-/dev/null}"
    )
}

# 选择类 Tk 窗口在输出结果后仍继续显示，等下一页 ready 后再退出。
# 这里读结果文件而不是等 wish 退出，这样旧窗口可以覆盖窗口切换的间隙。
_ui_tk_exec_choice() {
    local script=$1
    shift
    local root wish fc result_file ready_file status_file pid rc choice status_code
    if [[ -z ${CACHE_DIR:-} ]] || (( ! ${UI_TK_HANDOFF:-0} )); then
        _ui_tk_exec "$script" "$@"
        return $?
    fi
    root="$(_ui_tk_root)/tcltk"
    wish=$(_ui_tk_wish) || return 1
    if fc=$(_ui_fontconfig_file); then
        :
    else
        fc=""
    fi
    mkdir -p -- "$CACHE_DIR" 2>/dev/null || true
    result_file="$CACHE_DIR/.ui-choice.$$.$RANDOM"
    ready_file="$CACHE_DIR/ui-handoff.ready"
    status_file="$CACHE_DIR/.ui-status.$$.$RANDOM"
    : >"$result_file" || return 1
    : >"$status_file" || { rm -f -- "$result_file"; return 1; }
    (
        if [[ -n $fc ]]; then export FONTCONFIG_FILE="$fc"; fi
        export UI_WINDOW_STATE_FILE="$CACHE_DIR/ui-window.pos"
        export UI_WINDOW_READY_FILE="$ready_file"
        export UI_WINDOW_STATUS_FILE="$status_file"
        if [[ $wish == "$root/usr/bin/wish8.6" ]]; then
            export LD_LIBRARY_PATH="$root/usr/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
            export TCL_LIBRARY="$root/usr/lib/tcl8.6"
            export TK_LIBRARY="$root/usr/lib/tk8.6"
        fi
        exec "$wish" "$script" "$@"
    ) <&0 >"$result_file" 2>>"${MAIN_LOG:-/dev/null}" &
    pid=$!
    while :; do
        if IFS= read -r choice <"$result_file"; then
            rm -f -- "$result_file" "$status_file"
            printf '%s' "$choice"
            return 0
        fi
        if IFS= read -r status_code <"$status_file"; then
            rm -f -- "$result_file" "$status_file"
            if [[ $status_code =~ ^[0-9]+$ ]]; then
                return "$status_code"
            fi
            return 1
        fi
        if ! kill -0 "$pid" 2>/dev/null; then
            wait "$pid" 2>/dev/null
            rc=$?
            if IFS= read -r choice <"$result_file"; then
                rm -f -- "$result_file" "$status_file"
                printf '%s' "$choice"
                return 0
            fi
            if IFS= read -r status_code <"$status_file"; then
                rm -f -- "$result_file" "$status_file"
                if [[ $status_code =~ ^[0-9]+$ ]]; then
                    return "$status_code"
                fi
                return 1
            fi
            rm -f -- "$result_file" "$status_file"
            return $rc
        fi
        sleep 0.02
    done
}

_ui_tk_signal_ready() {
    if (( ${UI_TK_HANDOFF:-0} )) && [[ -n ${CACHE_DIR:-} ]]; then
        mkdir -p -- "$CACHE_DIR" 2>/dev/null || true
        : >"$CACHE_DIR/ui-handoff.ready"
    fi
}

# ui_tk_main <账号文字> <实例摘要> <程序版本> <Java 状态> <按钮...> <说明...>
ui_tk_main() {
    local account=$1 instance=$2 version=$3 java_status=$4
    shift 4
    _ui_tk_exec_choice "$MODULE_DIR/ui_main.tcl" "$account" "$instance" "$version" "$java_status" "$@"
}

_ui_tk_dialog() {
    _ui_tk_exec "$MODULE_DIR/ui_dialog.tcl" "$APP_VERSION" "$@"
}

_ui_tk_dialog_choice() {
    _ui_tk_exec_choice "$MODULE_DIR/ui_dialog.tcl" "$APP_VERSION" "$@"
}

ui_tk_gui_info() { _ui_tk_dialog info "$1" "${2:-}"; }
ui_tk_gui_error() { _ui_tk_dialog error "$1" "${2:-}"; }
ui_tk_gui_yesno() { _ui_tk_dialog yesno "$1" "${2:-}"; }
ui_tk_gui_input() { _ui_tk_dialog_choice input "$1" "${2:-}" "${3:-}"; }
ui_tk_gui_text() { _ui_tk_dialog_choice text "$1" "${2:-}"; }
ui_tk_gui_file_open() { _ui_tk_dialog file "$1" "${2:-$HOME}"; }
ui_tk_gui_buttons() {
    local title=$1 prompt=$2
    shift 2
    _ui_tk_dialog_choice buttons "$title" "$prompt" "$@"
}
ui_tk_gui_list() {
    local title=$1 prompt=$2
    shift 2
    _ui_tk_dialog_choice list "$title" "$prompt" "-" "$@"
}
ui_tk_gui_list_icons() {
    local icon_map=$1 title=$2 prompt=$3
    shift 3
    _ui_tk_dialog_choice list "$title" "$prompt" "$icon_map" "$@"
}
ui_tk_gui_progress() { _ui_tk_dialog progress "$1"; }
ui_tk_form() {
    local title=$1 prompt=$2 ok=$3 cancel=$4
    shift 4
    prompt=${prompt//\\n/$'\n'}
    _ui_tk_dialog_choice form "$title" "$prompt" "$ok" "$cancel" "$@"
}

_ui_current_instance_label() {
    local id=${CFG_SELECTED_VERSION:-} base loader label
    if [[ -z $id ]] || ! ui_version_installed "$id"; then
        printf '未选择实例'
        return 0
    fi
    base=$(version_base "$id" 2>/dev/null || true)
    loader=$(version_loader "$id" 2>/dev/null || true)
    case $loader in
        fabric)   label=Fabric ;;
        forge)    label=Forge ;;
        neoforge) label=NeoForge ;;
        *)        label=原版 ;;
    esac
    if [[ -n $base ]]; then
        printf 'MC %s · %s' "$base" "$label"
    else
        printf '%s' "$id"
    fi
}

_ui_java_status_label() {
    local candidate=${CFG_JAVA:-java} major
    if major=$(java_major_of "$candidate" 2>/dev/null); then
        printf 'Java %s' "$major"
    else
        printf 'Java 未找到'
    fi
}

# 主界面：侧边栏直接入口 + 启动按钮。优先使用本地 Tcl/Tk 窗口，否则回退到 zenity/yad 按钮。
ui_launcher_home() {
    local choice account_line instance_subtitle java_status
    local -a main_buttons=(账号管理 实例管理 下载 资源管理 设置)
    local -a main_descriptions=(
        "登录与切换账号"
        "启动与管理已安装的游戏实例"
        "下载与安装游戏及加载器"
        "Mod / 资源包 / 光影"
        "内存 / Java / 客户端 ID"
    )

    while :; do
        account_line=$(ms_account_display_name)
        instance_subtitle=$(_ui_current_instance_label)
        java_status=$(_ui_java_status_label)
        if ui_tk_available; then
            if ! choice=$(ui_tk_main "$account_line" "$instance_subtitle" "$APP_VERSION" "$java_status" \
                "${main_buttons[@]}" "${main_descriptions[@]}"); then
                return 0
            fi
        else
            if ! choice=$(gui_buttons "启动器" \
                "账号：$account_line\n当前版本：${CFG_SELECTED_VERSION:-未选择}    内存：$CFG_MEMORY MB\n\n点击按钮直接打开功能：" \
                "${main_buttons[@]}"); then
                return 0
            fi
        fi

        case $choice in
            账号管理) ui_account ;;
            启动游戏)
                if [[ -n ${CFG_SELECTED_VERSION:-} ]] && ui_version_installed "$CFG_SELECTED_VERSION"; then
                    if ui_launch_version "$CFG_SELECTED_VERSION"; then
                        return 0
                    fi
                else
                    ui_game_instances
                fi
                ;;
            实例管理|游戏实例管理) ui_game_instances ;;
            下载) ui_download_direct ;;
            资源管理) ui_resources ;;
            设置) ui_settings ;;
            *) ;;
        esac
        if (( UI_EXIT_LAUNCHER )); then
            return 0
        fi
    done
}

ui_main() {
    if ui_tk_available; then
        UI_TK_DIALOGS=1
        UI_TK_HANDOFF=1
    else
        UI_TK_DIALOGS=0
        UI_TK_HANDOFF=0
    fi
    if zenity_forms_available; then
        UI_FORMS_MODE=1
    else
        UI_FORMS_MODE=0
    fi

    if [[ $CFG_SETUP_DONE != 1 ]]; then
        ui_first_run || true
    fi

    ui_launcher_home
    _ui_tk_signal_ready
}
