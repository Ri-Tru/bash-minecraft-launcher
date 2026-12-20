#!/usr/bin/env bash
# ui.sh - 启动器界面
#
# 主界面仿照 HMCL / PCL：选择版本后直接“启动游戏”，其他操作收进“更多功能”。
# zenity 4.x 使用 forms 组合框实现单窗口首页；其他后端（以及不支持 forms 的
# zenity 版本）使用列表式首页，仍然可以直接点选版本启动。

UI_FORMS_MODE=0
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

ui_current_version_display() {
    local id=${CFG_SELECTED_VERSION:-}
    if [[ -z $id ]]; then
        printf '未选择'
    elif ! ui_version_installed "$id"; then
        printf '%s（未安装）' "$id"
    else
        ui_version_label "$id"
    fi
}

# 构建首页版本下拉框：当前版本在最前，其余版本随后。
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
    local title=${1:-选择 Minecraft 版本} rows id type status choice manual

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

        choice=$(printf '%s\n' "$rows" | gui_list "$title" \
            "显示最新 100 个版本。选中后点“确定”；也可以手动输入版本号。" \
            "版本号" "类型" "状态") || return 1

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

# ---------------------------------------------------------------------------
# 首次设置
# ---------------------------------------------------------------------------

ui_first_run_zenity() {
    local out rc value

    out=$(zenity --forms --title="首次设置 - $APP_NAME" \
        --text=$'欢迎使用 Bash Minecraft Launcher。\n这是一个离线启动器。\n\n请设置离线用户名和游戏内存；留空将使用 Player 和 2048 MB。' \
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

ui_first_run() {
    if [[ $CFG_SETUP_DONE == 1 ]]; then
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
    local new_user=$1 new_mem=$2 new_java=$3 new_dir=$4 new_threads=$5

    if [[ $new_user == "$CFG_USERNAME" && $new_mem == "$CFG_MEMORY" &&
          $new_java == "$CFG_JAVA" && $new_dir == "$CFG_GAME_DIR" &&
          $new_threads == "$CFG_THREADS" ]]; then
        return 0
    fi

    CFG_USERNAME=$new_user
    CFG_MEMORY=$new_mem
    CFG_JAVA=$new_java
    CFG_THREADS=$new_threads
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
    local new_user new_mem new_java new_dir new_threads

    text="当前设置"$'\n'"用户名：$CFG_USERNAME"$'\n'"内存：$CFG_MEMORY MB"$'\n'"Java：$CFG_JAVA"$'\n'"游戏目录：$CFG_GAME_DIR"$'\n'"并发下载数：$CFG_THREADS"$'\n\n'"只填写要修改的项目，留空表示保持不变。"

    out=$(zenity --forms --title="设置 - $APP_NAME" --text="$text" \
        --add-entry="新用户名（留空不变）" \
        --add-entry="新内存 MB（留空不变）" \
        --add-entry="新 Java 路径（留空不变）" \
        --add-entry="新游戏目录（留空不变）" \
        --add-entry="新并发下载数（留空不变）" \
        --separator=$'\x1f' --ok-label="保存" --cancel-label="取消" \
        --width=720 2>/dev/null)
    rc=$?
    (( rc == 0 )) || return 0

    ui_parse_fields 5 "$out"
    new_user=$(_ui_trim "${UI_FIELDS[0]}");   [[ -n $new_user ]] || new_user=$CFG_USERNAME
    new_mem=$(_ui_trim "${UI_FIELDS[1]}");     [[ -n $new_mem ]] || new_mem=$CFG_MEMORY
    new_java=$(_ui_trim "${UI_FIELDS[2]}");    [[ -n $new_java ]] || new_java=$CFG_JAVA
    new_dir=$(_ui_trim "${UI_FIELDS[3]}");     [[ -n $new_dir ]] || new_dir=$CFG_GAME_DIR
    new_threads=$(_ui_trim "${UI_FIELDS[4]}"); [[ -n $new_threads ]] || new_threads=$CFG_THREADS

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

    _ui_commit_settings "$new_user" "$new_mem" "$new_java" "$new_dir" "$new_threads"
    return 0
}

ui_settings_fallback() {
    local value
    local new_user new_mem new_java new_dir new_threads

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

    _ui_commit_settings "$new_user" "$new_mem" "$new_java" "$new_dir" "$new_threads"
    return 0
}

ui_settings() {
    if (( UI_FORMS_MODE )); then
        ui_settings_zenity
    else
        ui_settings_fallback
    fi
}

# ---------------------------------------------------------------------------
# Mod
# ---------------------------------------------------------------------------

# 选择一个已安装的 Fabric 版本作为 Mod 安装上下文。
ui_mods_pick_fabric() {
    local target="" rows id base

    if [[ -n ${CFG_SELECTED_VERSION:-} ]] && is_fabric_version "$CFG_SELECTED_VERSION"; then
        target=$CFG_SELECTED_VERSION
    fi
    if [[ -z $target ]]; then
        rows=$(installed_fabric_versions | while IFS= read -r id; do
            [[ -n $id ]] || continue
            base=$(version_base "$id" 2>/dev/null || true)
            printf '%s\t%s\n' "$id" "${base:-?}"
        done)
        if [[ -z $rows ]]; then
            if gui_yesno "需要 Fabric" "安装 Mod 需要 Fabric Loader，但当前没有已安装的 Fabric 版本。\n\n现在安装 Fabric 吗？"; then
                ui_install_fabric
            fi
            if [[ -n ${CFG_SELECTED_VERSION:-} ]] && is_fabric_version "$CFG_SELECTED_VERSION"; then
                printf '%s' "$CFG_SELECTED_VERSION"
                return 0
            fi
            return 1
        fi
        if ! target=$(printf '%s\n' "$rows" | gui_list "选择 Fabric 版本" \
            "当前选择的版本不是 Fabric。\n选择用于确定 Mod 兼容性的 Fabric 版本（Mod 安装到共享的 mods 目录）：" \
            "Fabric 版本" "Minecraft"); then
            return 1
        fi
    fi
    [[ -n $target ]] || return 1
    printf '%s' "$target"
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
    local mc=$1 query tmp project n

    query=$(gui_input "安装 Mod" "输入 Modrinth 搜索关键词（留空浏览热门 Mod）：" "") || return 0
    tmp="$CACHE_DIR/.mod-search-ui.$$.$RANDOM.json"
    if ! modrinth_search "$query" "$mc" "fabric" "$tmp" 20; then
        rm -f -- "$tmp"
        ui_main_error "搜索失败" "无法从 Modrinth 搜索 Mod。请检查网络连接。"
        return 0
    fi
    n=$(json_len /hits) || n=0
    if (( n == 0 )); then
        rm -f -- "$tmp"
        gui_info "没有结果" "没有找到兼容 Minecraft $mc / Fabric 的 Mod。"
        return 0
    fi
    if ! project=$(modrinth_search_rows | gui_list "安装 Mod - 搜索结果" \
        "Minecraft $mc · Fabric · 共 $n 条结果\n选中一个 Mod，将自动安装最新兼容版本及必需依赖。" \
        "项目 ID" "名称" "作者" "下载量" "简介"); then
        rm -f -- "$tmp"
        return 0
    fi
    rm -f -- "$tmp"
    ui_mod_install_run "$project" "$mc" "fabric"
    return 0
}

ui_mods_install_direct() {
    local target mc
    target=$(ui_mods_pick_fabric) || return 0
    mc=$(version_base "$target" 2>/dev/null || true)
    if [[ -z $mc ]]; then
        gui_error "安装 Mod" "无法确定版本 $target 对应的 Minecraft 版本。"
        return 0
    fi
    ui_mods_search_install "$mc"
    return 0
}

ui_mods_install_local() {
    local file base
    file=$(gui_file_open "本地安装 Mod" "${HOME}/Downloads") || return 0
    [[ -n $file ]] || return 0
    base=$(sanitize_filename "$file") || {
        gui_error "无法安装" "文件名无效：$file"
        return 0
    }
    if [[ -e "$MODS_DIR/$base" ]]; then
        gui_yesno "覆盖 Mod" "mods 目录中已存在 $base。\n\n要覆盖它吗？" || return 0
    fi
    if ! run_task "安装本地 Mod" task_mods_install_local "$file"; then
        ui_task_error "Mod 安装失败" "无法安装本地 Mod：$base\n\n仅支持包含 fabric.mod.json 的 Fabric Mod。"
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
        "以下为 mods 目录中的 JAR 文件（大小单位：字节）。选中后可删除：" "文件名" "大小") || return 0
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
# 更多功能
# ---------------------------------------------------------------------------

ui_more_menu() {
    local choice current

    current=$(ui_current_version_display)
    choice=$(printf '%s\n' \
        $'下载/安装游戏\t从 Mojang 官方下载或补全版本' \
        $'安装Fabric\t自动使用最新稳定版 Loader' \
        $'安装Mod\t在 Modrinth 搜索并安装（自动安装依赖）' \
        $'本地安装Mod\t选择 Fabric Mod 的 .jar 文件' \
        $'管理Mod\t查看或删除已安装的 Mod' \
        $'设置\t用户名、内存、Java、游戏目录' \
        $'查看日志\t任务、游戏与启动器日志' \
        $'返回启动页\t' |
        gui_list "更多功能" \
            "账号（离线）：$CFG_USERNAME\n当前版本：$current\n内存：$CFG_MEMORY MB\n\n选择要执行的操作：" \
            "操作" "说明") || return 0

    case $choice in
        下载/安装游戏) ui_download_direct ;;
        安装Fabric) ui_install_fabric ;;
        安装Mod) ui_mods_install_direct ;;
        本地安装Mod) ui_mods_install_local ;;
        管理Mod) ui_mods_manage ;;
        设置) ui_settings ;;
        查看日志) ui_logs ;;
        *) ;;
    esac
    return 0
}

# ---------------------------------------------------------------------------
# 首页
# ---------------------------------------------------------------------------

# zenity 4.x：单窗口首页，版本下拉框 + 启动游戏 / 更多功能 / 退出。
ui_zenity_dashboard() {
    local text out rc combo_values id placeholder status_line

    while :; do
        ui_build_version_choices
        status_line="离线账号：$CFG_USERNAME    内存：$CFG_MEMORY MB"
        placeholder=0

        if (( ${#DASH_LABELS[@]} == 0 )); then
            placeholder=1
            combo_values="（还没有安装游戏）"
            text="$status_line"$'\n\n'"还没有安装游戏。点击「启动游戏」开始下载，或点击「更多功能」。"
        else
            combo_values=$(IFS='|'; printf '%s' "${DASH_LABELS[*]}")
            text="$status_line"$'\n'"选择版本后点击「启动游戏」。下载游戏、安装 Fabric 或 Mod、修改设置请点击「更多功能」。"
        fi

        out=$(zenity --forms --title="$APP_NAME" --text="$text" \
            --add-combo="游戏版本" --combo-values="$combo_values" \
            --separator=$'\x1f' \
            --ok-label="启动游戏" --cancel-label="退出" --extra-button="更多功能" \
            --width=640 2>/dev/null)
        rc=$?

        if (( rc == 0 )); then
            if (( placeholder )); then
                ui_download_direct
            else
                id=${DASH_MAP[$out]:-}
                if [[ -n $id ]] && ui_launch_version "$id"; then
                    # 启动成功后退出启动器，避免重新打开的首页抢走游戏窗口焦点。
                    return 0
                fi
            fi
        elif [[ $out == "更多功能" ]]; then
            ui_more_menu
        else
            return 0
        fi
    done
}

# 其他后端：列表式首页，直接点选已安装版本即可启动。
ui_fallback_dashboard() {
    local rows choice i id label

    while :; do
        ui_build_version_choices
        rows=""
        for ((i = 0; i < ${#DASH_LABELS[@]}; i++)); do
            rows+="启动 ${DASH_LABELS[$i]}"$'\t'"点击启动"$'\n'
        done
        if (( ${#DASH_LABELS[@]} == 0 )); then
            rows+="下载/安装游戏"$'\t'"还没有安装游戏"$'\n'
        fi
        rows+="更多功能"$'\t'"下载游戏、安装 Fabric、Mod、设置、日志"$'\n'
        rows+="退出"$'\t'"关闭启动器"$'\n'

        choice=$(printf '%s' "$rows" | gui_list "启动器" \
            "离线账号：$CFG_USERNAME    内存：$CFG_MEMORY MB\n选择要启动的版本，或进入更多功能：" \
            "操作" "说明") || return 0

        if [[ $choice == 启动\ * ]]; then
            label=${choice#启动 }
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
            更多功能) ui_more_menu ;;
            退出|"") return 0 ;;
            *) ;;
        esac
    done
}

ui_main() {
    if zenity_dashboard_available; then
        UI_FORMS_MODE=1
    else
        UI_FORMS_MODE=0
    fi

    if [[ $CFG_SETUP_DONE != 1 ]]; then
        ui_first_run || true
    fi

    if (( UI_FORMS_MODE )); then
        ui_zenity_dashboard
    else
        ui_fallback_dashboard
    fi
}
