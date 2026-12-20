#!/usr/bin/env bash
# fabric.sh - Fabric Loader 元数据与版本描述文件安装。

FABRIC_META="https://meta.fabricmc.net/v2"

# 下载某个 Minecraft 版本的 Fabric Loader 列表到 JSON 文件。
fabric_fetch_loaders() {
    local mc=$1 dest=$2
    valid_version_id "$mc" || {
        log "非法 Minecraft 版本号: $mc"
        return 1
    }
    http_fetch "$FABRIC_META/versions/loader/$mc" "$dest" || {
        log "无法获取 Fabric Loader 列表（Minecraft $mc）"
        return 1
    }
    if ! json_load "$dest"; then
        return 1
    fi
    if ! json_is_array "#"; then
        log "Fabric Loader 列表格式异常"
        return 1
    fi
    return 0
}

# 选择最新稳定版 loader；没有稳定标记时退回列表第一项。
# 需先调用 fabric_fetch_loaders 并保持其 JSON 已加载。
fabric_choose_loader() {
    local n i stable ver
    n=$(json_len "#") || return 1
    if (( n == 0 )); then
        return 1
    fi
    for ((i = 0; i < n; i++)); do
        stable=${JV["/$i/loader/stable"]:-0}
        if [[ $stable == 1 ]]; then
            ver=${JV["/$i/loader/version"]:-}
            if [[ -n $ver ]]; then
                printf '%s' "$ver"
                return 0
            fi
        fi
    done
    ver=${JV[/0/loader/version]:-}
    [[ -n $ver ]] || return 1
    printf '%s' "$ver"
}

# 列出可用 loader（每行: version<TAB>stable(1/0)），最多 limit 条。
# 需先加载 loader 列表 JSON。
fabric_list_loaders() {
    local limit=${1:-20} n i ver stable count=0
    n=$(json_len "#") || return 1
    for ((i = 0; i < n && count < limit; i++)); do
        ver=${JV["/$i/loader/version"]:-}
        [[ -n $ver ]] || continue
        stable=${JV["/$i/loader/stable"]:-0}
        printf '%s\t%s\n' "$ver" "$stable"
        ((count++))
    done
}

# 下载并保存 Fabric Profile JSON。
# 输出 profile id；失败返回 1。
fabric_install_profile() {
    local mc=$1 loader=${2:-}
    local tmp n loaders_file id inherits main loads
    valid_version_id "$mc" || {
        log "非法 Minecraft 版本号: $mc"
        return 1
    }
    if [[ -z $loader ]]; then
        loaders_file="$CACHE_DIR/.fabric-loaders.$$.$RANDOM.json"
        fabric_fetch_loaders "$mc" "$loaders_file" || {
            rm -f -- "$loaders_file"
            return 1
        }
        loader=$(fabric_choose_loader) || {
            log "Minecraft $mc 没有可用的 Fabric Loader"
            rm -f -- "$loaders_file"
            return 1
        }
        rm -f -- "$loaders_file"
    fi
    valid_version_id "$loader" || {
        log "非法 Fabric Loader 版本号: $loader"
        return 1
    }

    tmp="$CACHE_DIR/.fabric-profile.$$.$RANDOM.json"
    http_fetch "$FABRIC_META/versions/loader/$mc/$loader/profile/json" "$tmp" || {
        log "无法获取 Fabric Profile（Minecraft $mc, Loader $loader）"
        rm -f -- "$tmp"
        return 1
    }
    json_load "$tmp" || {
        rm -f -- "$tmp"
        return 1
    }
    id=$(json_get /id || true)
    inherits=$(json_get /inheritsFrom || true)
    main=$(json_get /mainClass || true)
    valid_version_id "$id" || {
        log "Fabric 返回了非法版本 ID: ${id:-<空>}"
        rm -f -- "$tmp"
        return 1
    }
    if [[ $inherits != "$mc" || -z $main ]]; then
        log "Fabric Profile 内容异常（inheritsFrom=$inherits, mainClass=$main）"
        rm -f -- "$tmp"
        return 1
    fi
    n=$(json_len /libraries) || {
        log "Fabric Profile 缺少 libraries"
        rm -f -- "$tmp"
        return 1
    }
    (( n > 0 )) || {
        log "Fabric Profile 的 libraries 为空"
        rm -f -- "$tmp"
        return 1
    }

    mkdir -p "$VERSIONS_DIR/$id" || {
        rm -f -- "$tmp"
        return 1
    }
    mv -f -- "$tmp" "$VERSIONS_DIR/$id/$id.json" || {
        log "无法保存 Fabric Profile"
        return 1
    }
    : >"$VERSIONS_DIR/$id/.complete" 2>/dev/null || true
    log "Fabric Profile 已安装: $id (Minecraft $mc, Loader $loader)"
    printf '%s' "$id"
    return 0
}

# task_install_fabric <Minecraft 版本> <Loader 版本>
# 安装 Fabric Profile 及加载器所需库；结果 ID 写入 cache/fabric-install-result。
task_install_fabric() {
    local mc=$1 loader=$2 id list total
    local result_file="$CACHE_DIR/fabric-install-result"

    valid_version_id "$mc" || {
        log "非法 Minecraft 版本号: $mc"
        return 1
    }
    [[ -f "$VERSIONS_DIR/$mc/$mc.json" ]] || {
        log "尚未安装原版 Minecraft $mc，请先下载该版本"
        return 1
    }
    progress 5 "获取 Fabric Profile（MC $mc / Loader $loader）..."
    rm -f -- "$result_file"
    if ! id=$(fabric_install_profile "$mc" "$loader"); then
        return 1
    fi
    if ! valid_version_id "$id"; then
        log "Fabric 返回了非法版本 ID: $id"
        return 1
    fi
    printf '%s' "$id" >"$result_file" || {
        log "无法写入 Fabric 安装结果"
        return 1
    }

    progress 35 "分析 Fabric 依赖库..."
    prepare_version_metadata "$id" || return 1
    list="$CACHE_DIR/.fabric-dl.$$.$RANDOM.tsv"
    write_missing_downloads "$list" || {
        rm -f -- "$list"
        return 1
    }
    total=$(wc -l <"$list" 2>/dev/null | tr -d ' ')
    [[ $total =~ ^[0-9]+$ ]] || total=0
    if (( total > 0 )); then
        progress 40 "下载 Fabric 依赖库 ($total 个文件)..."
        if ! download_pool "$list" "$CFG_THREADS" 40 55 "下载 Fabric 依赖库"; then
            rm -f -- "$list"
            return 1
        fi
    else
        progress 95 "Fabric 依赖库已完整"
    fi
    rm -f -- "$list"
    progress 100 "Fabric Loader $loader 安装完成（$id）"
    return 0
}
