#!/usr/bin/env bash
# ui.sh - 图形界面工作流（主菜单、下载、启动、Fabric、Mod、设置、日志）。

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

ui_installed_rows() {
    local id label base
    while IFS= read -r id; do
        [[ -n $id ]] || continue
        if is_fabric_version "$id"; then
            base=$(version_base "$id" 2>/dev/null || true)
            label="Fabric · MC ${base:-?}"
        else
            label="原版 / 其他"
        fi
        printf '%s\t%s\n' "$id" "$label"
    done < <(installed_versions)
}

# 返回当前配置可用的版本；未选择或文件丢失时返回 1。
ui_selected_version_or_empty() {
    if [[ -n ${CFG_SELECTED_VERSION:-} ]] && ui_version_installed "$CFG_SELECTED_VERSION"; then
        printf '%s' "$CFG_SELECTED_VERSION"
        return 0
    fi
    return 1
}

# 从已安装版本中选一个写入 CFG_SELECTED_VERSION。
ui_choose_installed_version() {
    local title=$1 prompt=${2:-} rows id
    rows=$(ui_installed_rows)
    if [[ -z $rows ]]; then
        gui_info "$title" "还没有已安装的版本。\n请先在主菜单选择“下载 / 安装 Minecraft 版本”。"
        return 1
    fi
    id=$(printf '%s\n' "$rows" | gui_list "$title" "${prompt:-选择一个要使用的版本：}" \
        "版本" "类型") || return 1
    [[ -n $id ]] || return 1
    ui_version_installed "$id" || {
        gui_error "$title" "版本 $id 的文件不完整。"
        return 1
    }
    printf '%s' "$id"
    return 0
}

# 从 Mojang 清单中挑选版本（会重新加载清单）。
ui_pick_manifest_version() {
    local title=${1:-"选择 Minecraft 版本"} rows id
    manifest_load || {
        ui_main_error "$title" "无法获取 Mojang 版本清单。请检查网络连接。"
        return 1
    }
    rows=$(manifest_list_versions 100 | while IFS=$'\t' read -r id type; do
        [[ -n $id ]] || continue
        if [[ -f "$VERSIONS_DIR/$id/$id.json" ]]; then
            status="已安装"
        else
            status="未安装"
        fi
        printf '%s\t%s\t%s\n' "$id" "$(ui_version_type_label "$type")" "$status"
    done)
    id=$(printf '%s\n' "$rows" | gui_list "$title" "显示最新 100 个版本。选中后点“确定”。" \
        "版本号" "类型" "状态") || return 1
    [[ -n $id ]] || return 1
    printf '%s' "$id"
    return 0
}

# 安装/补全一个 Mojang 版本，并设为当前版本。成功返回 0。
ui_install_version_flow() {
    local id=$1 installed=0 prompt
    valid_version_id "$id" || {
        gui_error "安装版本" "非法版本号: $id"
        return 1
    }
    if [[ -f "$VERSIONS_DIR/$id/$id.json" ]]; then
        installed=1
    fi
    if (( installed )); then
        prompt="Minecraft $id 已经在本地。\n\n是否重新校验并补全文件？\n（已存在的有效文件不会重复下载）"
    else
        prompt="即将安装 Minecraft $id。\n\n将下载客户端、依赖库和资源文件（可能数百 MB），耗时取决于网络。\n\n继续吗？"
    fi
    gui_yesno "安装 Minecraft $id" "$prompt" || return 1

    if run_task "安装 Minecraft $id" task_install_version "$id"; then
        CFG_SELECTED_VERSION=$id
        if ! save_config; then
            gui_error "安装完成" "Minecraft $id 已安装，但保存配置失败。请检查配置目录权限。"
            return 0
        fi
        gui_info "安装完成" "Minecraft $id 已安装，并设为当前版本。\n\n现在可以在主菜单点击“启动游戏”。"
        return 0
    fi
    ui_task_error "安装失败" "Minecraft $id 安装失败。请查看下方日志。"
    return 1
}

# ---------------------------------------------------------------------------
# 首次设置
# ---------------------------------------------------------------------------

ui_first_run() {
    local force=${1:-0} value
    if [[ $CFG_SETUP_DONE == 1 && $force != 1 ]]; then
        return 0
    fi
    gui_info "欢迎使用" "欢迎使用 $APP_NAME！\n\n这是一个使用纯 Bash 编写的 Minecraft 启动器。\n当前版本使用离线账号登录（无需正版验证），支持 Mojang 版本下载、Fabric Loader 与 Modrinth Mod 安装。\n\n先设置用户名和内存，之后可以在“设置”中修改。"

    if value=$(gui_input "用户名" "请输入离线用户名（1-16 位字母、数字或下划线）：" "$CFG_USERNAME"); then
        if valid_username "$value"; then
            CFG_USERNAME=$value
        else
            gui_error "用户名无效" "用户名只能包含字母、数字和下划线，长度 1-16。已保留原用户名：$CFG_USERNAME"
        fi
    fi

    if value=$(gui_input "游戏内存" "分配给 Minecraft 的内存（MB，512-65536）：" "$CFG_MEMORY"); then
        if [[ $value =~ ^[0-9]+$ ]] && (( value >= 512 && value <= 65536 )); then
            CFG_MEMORY=$value
        else
            gui_error "内存值无效" "请输入 512 到 65536 之间的整数。已保留原设置：$CFG_MEMORY MB"
        fi
    fi

    CFG_SETUP_DONE=1
    if ! save_config; then
        gui_error "保存失败" "无法保存配置到：$CONFIG_FILE\n请检查目录权限。"
    fi
    return 0
}

# ---------------------------------------------------------------------------
# 下载版本
# ---------------------------------------------------------------------------

ui_download() {
    local choice id
    while :; do
        choice=$(printf '%s\n' \
            $'安装最新正式版\t下载 Mojang 当前最新正式版' \
            $'安装最新快照\t下载 Mojang 当前最新快照' \
            $'从版本列表选择\t浏览最新 100 个版本' \
            $'手动输入版本号\t例如 1.20.1 或 26.4.1' \
            $'刷新版本清单\t重新从 Mojang 获取版本列表' \
            $'返回主菜单\t' |
            gui_list "下载 / 安装 Minecraft" "版本文件来自 Mojang 官方服务器。\n安装完成后会自动设为当前版本。" \
                "操作" "说明") || return 0

        case $choice in
            安装最新正式版)
                manifest_load || {
                    ui_main_error "下载版本" "无法获取 Mojang 版本清单。请检查网络连接。"
                    continue
                }
                id=$(manifest_latest release) || {
                    gui_error "下载版本" "无法读取最新正式版信息。"
                    continue
                }
                ui_install_version_flow "$id" || true
                ;;
            安装最新快照)
                manifest_load || {
                    ui_main_error "下载版本" "无法获取 Mojang 版本清单。请检查网络连接。"
                    continue
                }
                id=$(manifest_latest snapshot) || {
                    gui_error "下载版本" "无法读取最新快照信息。"
                    continue
                }
                ui_install_version_flow "$id" || true
                ;;
            从版本列表选择)
                if id=$(ui_pick_manifest_version "选择要安装的版本"); then
                    ui_install_version_flow "$id" || true
                fi
                ;;
            手动输入版本号)
                id=$(gui_input "手动输入版本号" "输入版本号（例如 1.20.1、1.21.4、26.4.1）：" "") || continue
                id=${id//[[:space:]]/}
                if [[ -z $id ]]; then
                    continue
                fi
                if ! valid_version_id "$id"; then
                    gui_error "版本号无效" "版本号包含不支持的字符：$id"
                    continue
                fi
                manifest_load || {
                    ui_main_error "下载版本" "无法获取 Mojang 版本清单。请检查网络连接。"
                    continue
                }
                if [[ -z $(manifest_url_for "$id" || true) ]]; then
                    gui_error "找不到版本" "Mojang 版本清单中没有版本：$id"
                    continue
                fi
                ui_install_version_flow "$id" || true
                ;;
            刷新版本清单)
                if ensure_manifest 1; then
                    gui_info "版本清单" "已刷新 Mojang 版本清单。"
                else
                    ui_main_error "刷新失败" "无法刷新版本清单，且本地没有可用缓存。"
                fi
                ;;
            返回主菜单|"")
                return 0
                ;;
        esac
    done
}

# ---------------------------------------------------------------------------
# Fabric 安装
# ---------------------------------------------------------------------------

# 返回一个已安装的原版（非 Fabric/非继承）版本，供 Fabric 使用。
ui_pick_vanilla_for_fabric() {
    local choice manual id rows
    choice=$(printf '%s\n' \
        $'从已安装的原版版本选择\t' \
        $'从Mojang版本清单选择\t' \
        $'手动输入版本号\t' \
        $'返回\t' |
        gui_list "安装 Fabric Loader" "先选择要安装 Fabric 的 Minecraft 版本。" \
            "操作" "说明") || return 1

    case $choice in
        从已安装的原版版本选择)
            rows=$(while IFS= read -r id; do
                [[ -n $id ]] || continue
                if is_vanilla_version "$id"; then
                    printf '%s\t%s\n' "$id" "已安装"
                fi
            done < <(installed_versions))
            if [[ -z $rows ]]; then
                gui_info "安装 Fabric" "还没有已安装的原版版本。\n请先安装一个原版 Minecraft，或从版本清单选择。"
                return 1
            fi
            id=$(printf '%s\n' "$rows" | gui_list "选择原版版本" "选择一个已安装的原版版本：" \
                "版本" "状态") || return 1
            printf '%s' "$id"
            return 0
            ;;
        从Mojang版本清单选择)
            ui_pick_manifest_version "选择 Minecraft 版本" || return 1
            return 0
            ;;
        手动输入版本号)
            manual=$(gui_input "手动输入版本号" "输入要安装 Fabric 的 Minecraft 版本号（例如 1.21.4）：" "") || return 1
            manual=${manual//[[:space:]]/}
            valid_version_id "$manual" || {
                gui_error "版本号无效" "版本号包含不支持的字符：$manual"
                return 1
            }
            manifest_load || {
                ui_main_error "安装 Fabric" "无法获取 Mojang 版本清单。请检查网络连接。"
                return 1
            }
            if [[ -z $(manifest_url_for "$manual" || true) ]]; then
                gui_error "找不到版本" "Mojang 版本清单中没有版本：$manual"
                return 1
            fi
            printf '%s' "$manual"
            return 0
            ;;
        *)
            return 1
            ;;
    esac
}

ui_install_fabric() {
    local mc loader loaders_file candidate rows id result_file
    mc=$(ui_pick_vanilla_for_fabric) || return 0
    [[ -n $mc ]] || return 0

    if [[ ! -f "$VERSIONS_DIR/$mc/$mc.json" ]]; then
        if gui_yesno "需要先安装原版" "Minecraft $mc 还没有安装。\n\n安装 Fabric 需要先下载该原版版本。现在安装吗？"; then
            if ! ui_install_version_flow "$mc"; then
                return 0
            fi
        else
            return 0
        fi
    fi

    loaders_file="$CACHE_DIR/.fabric-loaders-ui.$$.$RANDOM.json"
    if ! fabric_fetch_loaders "$mc" "$loaders_file"; then
        rm -f -- "$loaders_file"
        ui_main_error "Fabric 安装失败" "无法获取 Minecraft $mc 的 Fabric Loader 列表。"
        return 0
    fi
    if ! candidate=$(fabric_choose_loader); then
        rm -f -- "$loaders_file"
        gui_error "Fabric 安装失败" "Minecraft $mc 没有可用的 Fabric Loader。"
        return 0
    fi

    if gui_yesno "Fabric Loader" "Minecraft $mc 的最新稳定版 Fabric Loader 是 $candidate。\n\n使用这个版本吗？\n选择“取消”可以从列表挑选其它 Loader 版本。"; then
        loader=$candidate
    else
        rows=$(fabric_list_loaders 20 | while IFS=$'\t' read -r ver stable; do
            [[ -n $ver ]] || continue
            if [[ $stable == 1 ]]; then
                printf '%s\t%s\n' "$ver" "稳定版"
            else
                printf '%s\t%s\n' "$ver" "测试版"
            fi
        done)
        if ! loader=$(printf '%s\n' "$rows" | gui_list "选择 Fabric Loader" \
            "Minecraft $mc 可用的 Loader（最新 20 个）：" "Loader 版本" "类型"); then
            rm -f -- "$loaders_file"
            return 0
        fi
    fi
    rm -f -- "$loaders_file"
    loader=${loader//[[:space:]]/}
    valid_version_id "$loader" || {
        gui_error "Fabric Loader 无效" "非法 Loader 版本号：$loader"
        return 0
    }

    if run_task "安装 Fabric Loader" task_install_fabric "$mc" "$loader"; then
        result_file="$CACHE_DIR/fabric-install-result"
        id=$(cat -- "$result_file" 2>/dev/null || true)
        if ! valid_version_id "$id" || ! ui_version_installed "$id"; then
            gui_error "Fabric 安装" "Fabric 安装任务结束，但没有找到生成的版本。"
            return 0
        fi
        CFG_SELECTED_VERSION=$id
        if ! save_config; then
            gui_error "Fabric 安装" "Fabric 已安装（$id），但保存配置失败。"
            return 0
        fi
        gui_info "Fabric 安装完成" "Fabric Loader $loader 已安装到 Minecraft $mc。\n\n版本 ID：$id\n已设为当前版本，可以开始安装 Mod 或启动游戏。"
    else
        ui_task_error "Fabric 安装失败" "无法安装 Fabric Loader $loader（Minecraft $mc）。"
    fi
    return 0
}

# ---------------------------------------------------------------------------
# 设置
# ---------------------------------------------------------------------------

ui_settings_choose_version() {
    local id
    id=$(ui_choose_installed_version "选择当前版本" "选择主菜单“启动游戏”使用的版本：") || return 1
    CFG_SELECTED_VERSION=$id
    if ! save_config; then
        gui_error "保存失败" "无法保存配置。"
        return 1
    fi
    gui_info "当前版本" "当前版本已设置为：$id"
    return 0
}

ui_settings() {
    local choice value current tmp
    while :; do
        current=${CFG_SELECTED_VERSION:-未选择}
        if [[ -n ${CFG_SELECTED_VERSION:-} ]] && ! ui_version_installed "$CFG_SELECTED_VERSION"; then
            current="$current（未安装）"
        fi
        choice=$(printf '%s\n' \
            "修改用户名"$'\t'"当前：$CFG_USERNAME" \
            "修改内存"$'\t'"当前：$CFG_MEMORY MB" \
            "修改Java路径"$'\t'"当前：$CFG_JAVA" \
            "修改游戏目录"$'\t'"当前：$CFG_GAME_DIR" \
            "修改并发下载数"$'\t'"当前：$CFG_THREADS" \
            "选择当前版本"$'\t'"当前：$current" \
            "重新运行初始设置"$'\t'"重新设置用户名与内存" \
            "返回主菜单"$'\t'"-" |
            gui_list "设置" "所有设置保存在：$CONFIG_FILE" "设置项" "当前值") || return 0

        case $choice in
            修改用户名)
                value=$(gui_input "修改用户名" "离线用户名（1-16 位字母、数字或下划线）：" "$CFG_USERNAME") || continue
                if valid_username "$value"; then
                    CFG_USERNAME=$value
                    save_config || gui_error "保存失败" "无法保存配置。"
                else
                    gui_error "用户名无效" "用户名只能包含字母、数字和下划线，长度 1-16。"
                fi
                ;;
            修改内存)
                value=$(gui_input "修改内存" "游戏内存（MB，512-65536）：" "$CFG_MEMORY") || continue
                if [[ $value =~ ^[0-9]+$ ]] && (( value >= 512 && value <= 65536 )); then
                    CFG_MEMORY=$value
                    save_config || gui_error "保存失败" "无法保存配置。"
                else
                    gui_error "内存值无效" "请输入 512 到 65536 之间的整数。"
                fi
                ;;
            修改Java路径)
                value=$(gui_input "修改 Java 路径" "Java 可执行文件路径（留空则使用 PATH 中的 java）：" "$CFG_JAVA") || continue
                value=${value:-java}
                if [[ $value == */* ]]; then
                    if [[ ! -x $value ]]; then
                        gui_error "Java 路径无效" "文件不存在或不可执行：$value"
                        continue
                    fi
                    java_major_of "$value" >/dev/null || {
                        gui_error "Java 路径无效" "无法运行或识别该 Java：$value"
                        continue
                    }
                elif ! command -v "$value" >/dev/null 2>&1; then
                    gui_error "Java 路径无效" "在 PATH 中找不到：$value"
                    continue
                fi
                CFG_JAVA=$value
                save_config || gui_error "保存失败" "无法保存配置。"
                gui_info "Java 路径" "Java 路径已设置为：$CFG_JAVA"
                ;;
            修改游戏目录)
                value=$(gui_input "修改游戏目录" "Minecraft 游戏目录（绝对路径）。\n版本、资源、mods 和存档都会放在这里：" "$CFG_GAME_DIR") || continue
                [[ -n $value ]] || continue
                if [[ $value != /* ]]; then
                    gui_error "游戏目录无效" "请输入绝对路径。"
                    continue
                fi
                if [[ -e $value && ! -d $value ]]; then
                    gui_error "游戏目录无效" "目标路径已存在但不是目录：$value"
                    continue
                fi
                if ! mkdir -p "$value" 2>/dev/null; then
                    gui_error "游戏目录无效" "无法创建目录：$value"
                    continue
                fi
                CFG_GAME_DIR=$value
                set_default_paths
                ensure_dirs || true
                if [[ -n ${CFG_SELECTED_VERSION:-} ]] && ! ui_version_installed "$CFG_SELECTED_VERSION"; then
                    CFG_SELECTED_VERSION=""
                fi
                save_config || gui_error "保存失败" "无法保存配置。"
                gui_info "游戏目录" "游戏目录已设置为：$CFG_GAME_DIR\n\n原来目录中的版本与存档不会自动移动。"
                ;;
            修改并发下载数)
                value=$(gui_input "并发下载数" "同时下载的文件数（1-16，推荐 8）：" "$CFG_THREADS") || continue
                if [[ $value =~ ^[0-9]+$ ]] && (( value >= 1 && value <= 16 )); then
                    CFG_THREADS=$value
                    save_config || gui_error "保存失败" "无法保存配置。"
                else
                    gui_error "并发数无效" "请输入 1 到 16 之间的整数。"
                fi
                ;;
            选择当前版本)
                ui_settings_choose_version || true
                ;;
            重新运行初始设置)
                ui_first_run 1
                ;;
            返回主菜单|"")
                return 0
                ;;
        esac
    done
}

# ---------------------------------------------------------------------------
# 启动
# ---------------------------------------------------------------------------

ui_launch() {
    local version
    version=$(ui_selected_version_or_empty) || {
        if version=$(ui_choose_installed_version "启动游戏" "当前没有设置版本。请选择一个已安装的版本："); then
            CFG_SELECTED_VERSION=$version
            save_config || true
        else
            if gui_yesno "还没有版本" "没有可启动的 Minecraft 版本。\n\n现在去下载 / 安装一个版本吗？"; then
                ui_download
            fi
            return 0
        fi
    }

    if ! ui_version_installed "$version"; then
        gui_error "启动失败" "版本 $version 的文件不完整，请重新安装。"
        return 0
    fi
    if run_task "启动 Minecraft $version" task_launch "$version"; then
        gui_info "启动成功" "Minecraft $version 已启动。\n\n如果游戏窗口稍后才出现，请稍等几秒。\n日志位置：$LOG_DIR\n\n提示：当前为离线账号 $CFG_USERNAME，只能进入单机或离线服务器。"
    else
        ui_task_error "启动失败" "Minecraft $version 没有成功启动。\n\n可以检查：Java 版本是否满足要求、显卡驱动、日志中的错误信息。"
    fi
    return 0
}

# ---------------------------------------------------------------------------
# Mod 管理
# ---------------------------------------------------------------------------

# 选择一个已安装的 Fabric 版本作为 Mod 安装上下文。
ui_mods_pick_fabric() {
    local target="" rows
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
            "当前选择的版本不是 Fabric。\n选择用于确定 Mod 兼容性的 Fabric 版本（Mod 会安装到共享的 mods 目录）：" \
            "Fabric 版本" "Minecraft"); then
            return 1
        fi
    fi
    [[ -n $target ]] || return 1
    printf '%s' "$target"
    return 0
}

ui_mod_install_run() {
    local project=$1 mc=$2 loader=$3 version=${4:-}
    if run_task "安装 Mod" task_modrinth_install "$project" "$mc" "$loader" "$version"; then
        gui_info "Mod 安装完成" "已安装项目 $project 的最新兼容版本（MC $mc / $loader）。\n\n必需的依赖已自动安装。\n重启 Minecraft 后生效。"
    else
        ui_task_error "Mod 安装失败" "项目 $project 安装失败。"
    fi
}

ui_mods_search_install() {
    local mc=$1 query tmp project version n
    query=$(gui_input "搜索 Mod" "输入 Modrinth 搜索关键词（留空则浏览热门 Mod）：" "") || return 0
    tmp="$CACHE_DIR/.mod-search-ui.$$.$RANDOM.json"
    if ! modrinth_search "$query" "$mc" "fabric" "$tmp" 20; then
        rm -f -- "$tmp"
        ui_main_error "搜索失败" "无法从 Modrinth 搜索 Mod。请检查网络连接。"
        return 0
    fi
    n=$(json_len /hits) || n=0
    if (( n == 0 )); then
        rm -f -- "$tmp"
        gui_info "没有结果" "没有找到兼容 Minecraft $mc / Fabric 的 Mod。\n可以换个关键词，或确认该版本已有 Mod 支持。"
        return 0
    fi
    if ! project=$(modrinth_search_rows | gui_list "Modrinth 搜索结果" \
        "Minecraft $mc · Fabric · 共 $n 条结果\n选中一个 Mod，然后点“确定”查看版本。" \
        "项目 ID" "名称" "作者" "下载量" "简介"); then
        rm -f -- "$tmp"
        return 0
    fi
    if ! modrinth_project_versions "$project" "$mc" "fabric" "$tmp"; then
        rm -f -- "$tmp"
        ui_main_error "获取版本失败" "无法获取项目 $project 的兼容版本。"
        return 0
    fi
    n=$(json_len "#") || n=0
    if (( n == 0 )); then
        rm -f -- "$tmp"
        gui_info "没有兼容版本" "项目 $project 目前没有兼容 Minecraft $mc / Fabric 的版本。"
        return 0
    fi
    if ! version=$(modrinth_version_rows 15 | gui_list "选择 Mod 版本" \
        "项目 $project · Minecraft $mc · Fabric\n选择一个版本安装；其必需依赖会自动解析。" \
        "版本 ID" "版本号" "类型" "发布日期"); then
        rm -f -- "$tmp"
        return 0
    fi
    rm -f -- "$tmp"
    ui_mod_install_run "$project" "$mc" "fabric" "$version"
}

ui_mods_install_local() {
    local file base
    file=$(gui_file_open "选择 Fabric Mod" "${HOME}/Downloads") || return 0
    [[ -n $file ]] || return 0
    base=$(sanitize_filename "$file") || {
        gui_error "无法安装" "文件名无效：$file"
        return 0
    }
    if [[ -e "$MODS_DIR/$base" ]]; then
        gui_yesno "覆盖 Mod" "mods 目录中已存在 $base。\n\n要覆盖它吗？" || return 0
    fi
    if run_task "安装本地 Mod" task_mods_install_local "$file"; then
        gui_info "Mod 安装完成" "已将 $base 复制到 mods 目录。\n\n重启 Minecraft 后生效。"
    else
        ui_task_error "Mod 安装失败" "无法安装本地 Mod：$base\n\n仅支持包含 fabric.mod.json 的 Fabric Mod。"
    fi
}

ui_mods_manage() {
    local rows name size file
    rows=$(while IFS= read -r file; do
        [[ -n $file ]] || continue
        size=$(stat -c %s -- "$MODS_DIR/$file" 2>/dev/null || echo "?")
        printf '%s\t%s\n' "$file" "$size"
    done < <(mods_installed_files))
    if [[ -z $rows ]]; then
        gui_info "已安装 Mod" "mods 目录中没有 Mod。\n\n目录：$MODS_DIR"
        return 0
    fi
    name=$(printf '%s\n' "$rows" | gui_list "管理已安装 Mod" \
        "以下为 mods 目录中的 JAR 文件（大小单位：字节）：" "文件名" "大小") || return 0
    [[ -n $name ]] || return 0
    if gui_yesno "删除 Mod" "确定删除 $name 吗？\n\n此操作不可撤销。删除后请重启游戏。"; then
        if mods_remove_file "$name"; then
            gui_info "已删除" "已删除 Mod：$name"
        else
            gui_error "删除失败" "无法删除 $name。请检查文件权限。"
        fi
    fi
    return 0
}

ui_mods() {
    local target mc choice
    target=$(ui_mods_pick_fabric) || return 0
    [[ -n $target ]] || return 0
    mc=$(version_base "$target" 2>/dev/null || true)
    if [[ -z $mc ]]; then
        gui_error "Mod 管理" "无法确定版本 $target 对应的 Minecraft 版本。"
        return 0
    fi

    while :; do
        choice=$(printf '%s\n' \
            $'搜索并安装Mod（Modrinth）\t搜索兼容当前版本与 Fabric 的 Mod' \
            $'从本地文件安装Mod\t选择包含 fabric.mod.json 的 JAR' \
            $'管理已安装Mod\t查看或删除 mods 目录中的 Mod' \
            $'返回主菜单\t' |
            gui_list "Mod 管理" "Fabric 版本：$target\nMinecraft 版本：$mc\nMod 目录：$MODS_DIR" \
                "操作" "说明") || return 0
        case $choice in
            搜索并安装Mod（Modrinth）) ui_mods_search_install "$mc" ;;
            从本地文件安装Mod) ui_mods_install_local ;;
            管理已安装Mod) ui_mods_manage ;;
            返回主菜单|"") return 0 ;;
        esac
    done
}

# ---------------------------------------------------------------------------
# 日志
# ---------------------------------------------------------------------------

ui_logs() {
    local choice
    while :; do
        choice=$(printf '%s\n' \
            $'查看最近任务日志\t' \
            $'查看最近游戏日志\t' \
            $'查看启动器日志\t' \
            $'打开日志目录\t' \
            $'返回主菜单\t' |
            gui_list "日志" "日志目录：$LOG_DIR" "操作" "说明") || return 0
        case $choice in
            查看最近任务日志) gui_text "最近任务日志" "$LATEST_TASK_LOG" ;;
            查看最近游戏日志) gui_text "最近游戏日志" "$LATEST_GAME_LOG" ;;
            查看启动器日志) gui_text "启动器日志" "$MAIN_LOG" ;;
            打开日志目录)
                if have xdg-open && [[ $GUI_BACKEND != tui ]]; then
                    xdg-open "$LOG_DIR" >/dev/null 2>&1 &
                elif have open && [[ $GUI_BACKEND != tui ]]; then
                    open "$LOG_DIR" >/dev/null 2>&1 &
                else
                    gui_info "日志目录" "$LOG_DIR"
                fi
                ;;
            返回主菜单|"") return 0 ;;
        esac
    done
}

# ---------------------------------------------------------------------------
# 主菜单
# ---------------------------------------------------------------------------

ui_main() {
    local current choice
    if [[ $CFG_SETUP_DONE != 1 ]]; then
        ui_first_run || true
    fi

    while :; do
        current=${CFG_SELECTED_VERSION:-未选择}
        if [[ -n ${CFG_SELECTED_VERSION:-} ]] && ! ui_version_installed "$CFG_SELECTED_VERSION"; then
            current="$current（未安装）"
        fi
        choice=$(printf '%s\n' \
            $'启动游戏\t使用当前版本开始游戏' \
            $'下载/安装版本\t从 Mojang 官方下载' \
            $'安装Fabric\t为原版版本安装 Fabric Loader' \
            $'安装/管理Mod\tModrinth 搜索、本地安装、删除' \
            $'设置\t用户名、内存、Java、游戏目录' \
            $'查看日志\t任务、游戏与启动器日志' \
            $'退出\t关闭启动器' |
            gui_list "主菜单" "账号（离线）：$CFG_USERNAME\n当前版本：$current\n内存：$CFG_MEMORY MB\n\n选择要执行的操作：" \
                "操作" "说明") || return 0

        case $choice in
            启动游戏) ui_launch ;;
            下载/安装版本) ui_download ;;
            安装Fabric) ui_install_fabric ;;
            安装/管理Mod) ui_mods ;;
            设置) ui_settings ;;
            查看日志) ui_logs ;;
            退出|"") return 0 ;;
        esac
    done
}
