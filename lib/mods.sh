#!/usr/bin/env bash
# mods.sh - Modrinth 搜索、依赖解析、Mod 下载与本地 Mod 管理。

MODRINTH_API="https://api.modrinth.com/v2"
MOD_MANIFEST_NAME=".installed.tsv"

# 搜索结果写入 outfile 并加载到 JV/JT；调用后可直接使用 /hits 数组。
modrinth_search() {
    local query=${1:-} mc=${2:-} loader=${3:-fabric} outfile=$4 limit=${5:-20}
    local facets url
    [[ -n $mc ]] || {
        log "缺少 Minecraft 版本"
        return 1
    }
    valid_version_id "$mc" || {
        log "非法 Minecraft 版本号: $mc"
        return 1
    }
    facets="[[\"project_type:mod\"],[\"versions:$mc\"],[\"categories:$loader\"]]"
    url="$MODRINTH_API/search?query=$(urlencode "$query")&facets=$(urlencode "$facets")&limit=$limit&index=relevance"
    http_fetch "$url" "$outfile" || {
        log "Modrinth 搜索请求失败"
        return 1
    }
    json_load "$outfile" || return 1
    json_is_array /hits || {
        log "Modrinth 搜索响应格式异常"
        return 1
    }
    return 0
}

# 当前加载的搜索结果 -> "<project_id>\t<title>\t<author>\t<downloads>\t<description>"
modrinth_search_rows() {
    local n i pid title author downloads desc
    n=$(json_len /hits) || return 1
    for ((i = 0; i < n; i++)); do
        pid=${JV["/hits/$i/project_id"]:-}
        [[ -n $pid ]] || continue
        title=$(list_cell "${JV["/hits/$i/title"]:-}")
        author=$(list_cell "${JV["/hits/$i/author"]:-}")
        downloads=${JV["/hits/$i/downloads"]:-0}
        desc=$(list_cell "${JV["/hits/$i/description"]:-}")
        printf '%s\t%s\t%s\t%s\t%s\n' "$pid" "${title:--}" "${author:--}" "$downloads" "${desc:--}"
    done
}

# 获取与 MC 版本、加载器兼容的版本列表，写入 outfile 并加载。
# 调用后 / 数组按 API 顺序排列（通常是发布时间从新到旧）。
modrinth_project_versions() {
    local project=$1 mc=$2 loader=$3 outfile=$4
    local loaders_enc versions_enc url
    [[ $project =~ ^[A-Za-z0-9._-]+$ ]] || {
        log "非法 Modrinth 项目 ID: $project"
        return 1
    }
    valid_version_id "$mc" || {
        log "非法 Minecraft 版本号: $mc"
        return 1
    }
    loaders_enc=$(urlencode "[\"$loader\"]")
    versions_enc=$(urlencode "[\"$mc\"]")
    url="$MODRINTH_API/project/$project/version?loaders=$loaders_enc&game_versions=$versions_enc"
    http_fetch "$url" "$outfile" || {
        log "无法获取项目 $project 的版本列表"
        return 1
    }
    json_load "$outfile" || return 1
    if ! json_is_array "#"; then
        log "项目 $project 的版本列表格式异常"
        return 1
    fi
    return 0
}

# 当前版本列表中第 idx 个版本的版本号/日期，供界面选择。
# 输出: "<version_id>\t<version_number>\t<version_type>\t<date_published>"
modrinth_version_rows() {
    local limit=${1:-15} n i vid vnum vtype date count=0
    n=$(json_len "#") || return 1
    for ((i = 0; i < n && count < limit; i++)); do
        vid=${JV["/$i/id"]:-}
        [[ -n $vid ]] || continue
        vnum=$(list_cell "${JV["/$i/version_number"]:-}")
        vtype=${JV["/$i/version_type"]:-release}
        date=${JV["/$i/date_published"]:-}
        date=${date%%T*}
        printf '%s\t%s\t%s\t%s\n' "$vid" "${vnum:--}" "$vtype" "${date:--}"
        ((count++))
    done
}

# 从当前版本列表中选择第 idx 个版本的主文件，填充 MR_* 全局变量。
# 返回 1 如果索引无效或没有文件。
MR_VERSION_ID=""
MR_VERSION_NUMBER=""
MR_VERSION_TYPE=""
MR_FILE_NAME=""
MR_FILE_URL=""
MR_FILE_SHA1=""

_mod_version_file() {
    local idx=$1 vp files n i chosen=-1 primary fname url sha1
    vp="/$idx"
    json_has "$vp" || return 1
    files="$vp/files"
    n=$(json_len "$files" 2>/dev/null) || return 1
    (( n > 0 )) || return 1

    for ((i = 0; i < n; i++)); do
        primary=${JV["$files/$i/primary"]:-0}
        if [[ $primary == 1 ]]; then
            chosen=$i
            break
        fi
    done
    (( chosen >= 0 )) || chosen=0

    fname=${JV["$files/$chosen/filename"]:-}
    url=${JV["$files/$chosen/url"]:-}
    sha1=${JV["$files/$chosen/hashes/sha1"]:-}
    [[ -n $fname && -n $url ]] || return 1
    fname=$(sanitize_filename "$fname") || return 1
    [[ $fname == *.jar ]] || {
        log "Modrinth 文件不是 .jar: $fname"
        return 1
    }

    MR_VERSION_ID=${JV["$vp/id"]:-}
    MR_VERSION_NUMBER=${JV["$vp/version_number"]:-}
    MR_VERSION_TYPE=${JV["$vp/version_type"]:-release}
    MR_FILE_NAME=$fname
    MR_FILE_URL=$url
    MR_FILE_SHA1=$sha1
    return 0
}

# 在版本列表中按 version_id 查找索引；找不到返回 1。
modrinth_find_version_index() {
    local want=$1 n i
    n=$(json_len "#") || return 1
    for ((i = 0; i < n; i++)); do
        if [[ ${JV["/$i/id"]:-} == "$want" ]]; then
            printf '%s' "$i"
            return 0
        fi
    done
    return 1
}

# 把新安装记录合并进 mods/.installed.tsv，并删除同一项目的旧版本文件。
_mods_apply_manifest() {
    local state=$1 manifest="$MODS_DIR/$MOD_MANIFEST_NAME"
    local p v vn f oldp oldv oldvn oldf oldbase tmp
    local -A replace=() newname=()

    [[ -s $state ]] || return 0
    while IFS=$'\t' read -r p v vn f; do
        [[ -n ${p:-} && -n ${f:-} ]] || continue
        replace[$p]=1
        newname[$p]=$f
    done <"$state"

    # 先删除被替换项目的旧 jar（新文件名不同的情况）
    if [[ -f $manifest ]]; then
        while IFS=$'\t' read -r oldp oldv oldvn oldf; do
            [[ -n ${oldp:-} && -n ${oldf:-} ]] || continue
            [[ -n ${replace[$oldp]+x} ]] || continue
            [[ $oldf == "${newname[$oldp]}" ]] && continue
            oldbase=$(sanitize_filename "$oldf") || continue
            [[ $oldf == "$oldbase" ]] || continue
            rm -f -- "$MODS_DIR/$oldbase" 2>/dev/null || true
        done <"$manifest"
    fi

    tmp="$manifest.tmp.$$"
    : >"$tmp" || return 1
    if [[ -f $manifest ]]; then
        while IFS=$'\t' read -r oldp oldv oldvn oldf; do
            [[ -n ${oldp:-} && -n ${oldf:-} ]] || continue
            [[ -n ${replace[$oldp]+x} ]] && continue
            printf '%s\t%s\t%s\t%s\n' "$oldp" "$oldv" "$oldvn" "$oldf" >>"$tmp"
        done <"$manifest"
    fi
    cat -- "$state" >>"$tmp" || {
        rm -f -- "$tmp"
        return 1
    }
    mv -f -- "$tmp" "$manifest" || {
        rm -f -- "$tmp"
        return 1
    }
    return 0
}

# task_modrinth_install <project_id> <mc_version> <loader> [pinned_version_id]
# 在 run_task 中运行；stdout 仅输出进度协议。
task_modrinth_install() {
    local project=$1 mc=$2 loader=${3:-fabric} pinned=${4:-}
    local plan state api
    local -a queue_p=("$project") queue_v=("$pinned")
    local -A seen=()
    local qi=0 p vpin n i idx found depn j dep_pid dep_vid dep_type
    local v_id v_num fname url sha1 dest count=0

    [[ $project =~ ^[A-Za-z0-9._-]+$ ]] || {
        log "非法 Modrinth 项目 ID: $project"
        return 1
    }
    valid_version_id "$mc" || {
        log "非法 Minecraft 版本号: $mc"
        return 1
    }
    seen["$project"]=1

    progress 2 "解析 Mod 版本与依赖..."
    plan="$CACHE_DIR/.mod-plan.$$.$RANDOM.tsv"
    state="$CACHE_DIR/.mod-state.$$.$RANDOM.tsv"
    api="$CACHE_DIR/.mod-versions.$$.$RANDOM.json"
    : >"$plan" || return 1
    : >"$state" || return 1

    while (( qi < ${#queue_p[@]} )); do
        p=${queue_p[$qi]}
        vpin=${queue_v[$qi]}
        ((qi++))

        if (( ${#queue_p[@]} > 40 )); then
            log "依赖数量过多（超过 40 个项目），停止解析"
            rm -f -- "$plan" "$state" "$api"
            return 1
        fi
        progress 4 "解析项目 $p 的兼容版本..."
        if ! modrinth_project_versions "$p" "$mc" "$loader" "$api"; then
            rm -f -- "$plan" "$state" "$api"
            return 1
        fi

        n=$(json_len "#") || n=0
        if (( n == 0 )); then
            log "项目 $p 没有兼容 Minecraft $mc / $loader 的版本"
            rm -f -- "$plan" "$state" "$api"
            return 1
        fi

        idx=0
        found=0
        if [[ -n $vpin ]]; then
            for ((i = 0; i < n; i++)); do
                if [[ ${JV["/$i/id"]:-} == "$vpin" ]]; then
                    idx=$i
                    found=1
                    break
                fi
            done
            if (( !found )); then
                log "依赖指定的版本 $vpin 不在兼容列表中，项目 $p 改用最新兼容版本"
            fi
        fi

        if ! _mod_version_file "$idx"; then
            log "项目 $p 的版本缺少可下载的主文件"
            rm -f -- "$plan" "$state" "$api"
            return 1
        fi
        v_id=$MR_VERSION_ID
        v_num=$MR_VERSION_NUMBER
        fname=$MR_FILE_NAME
        url=$MR_FILE_URL
        sha1=$MR_FILE_SHA1

        # 先收集依赖（依赖信息仍在当前版本 JSON 中）
        depn=0
        if json_is_array "/$idx/dependencies"; then
            depn=$(json_len "/$idx/dependencies")
        fi
        for ((j = 0; j < depn; j++)); do
            dep_type=${JV["/$idx/dependencies/$j/dependency_type"]:-}
            [[ $dep_type == required ]] || continue
            dep_pid=${JV["/$idx/dependencies/$j/project_id"]:-}
            dep_vid=${JV["/$idx/dependencies/$j/version_id"]:-}
            [[ -n $dep_pid ]] || continue
            if [[ ! $dep_pid =~ ^[A-Za-z0-9._-]+$ ]]; then
                log "忽略非法的依赖项目 ID: $dep_pid"
                continue
            fi
            [[ -n ${seen[$dep_pid]+x} ]] && continue
            seen["$dep_pid"]=1
            queue_p+=("$dep_pid")
            queue_v+=("$dep_vid")
        done

        dest="$MODS_DIR/$fname"
        _queue_if_needed "$url" "$dest" "$sha1" "Mod $fname" "$plan"
        printf '%s\t%s\t%s\t%s\n' "$p" "$v_id" "$v_num" "$fname" >>"$state"
        ((count++))
    done
    rm -f -- "$api"

    progress 8 "共解析出 $count 个 Mod，开始下载..."
    if ! download_pool "$plan" "$CFG_THREADS" 10 85 "下载 Mod"; then
        rm -f -- "$plan" "$state"
        return 1
    fi
    if ! _mods_apply_manifest "$state"; then
        log "无法更新 Mod 清单"
        rm -f -- "$plan" "$state"
        return 1
    fi
    rm -f -- "$plan" "$state"
    progress 100 "Mod 安装完成（共 $count 个）"
    return 0
}

# ---------------------------------------------------------------------------
# 已安装 Mod（本地文件）
# ---------------------------------------------------------------------------

# 列出 mods 目录下的 .jar 文件（每行一个文件名）
mods_installed_files() {
    local f base
    shopt -s nullglob
    for f in "$MODS_DIR"/*.jar; do
        [[ -f $f ]] || continue
        base=${f##*/}
        printf '%s\n' "$base"
    done
    shopt -u nullglob
}

# 删除一个已安装的 jar，并同步清理清单。参数必须是不含路径的文件名。
mods_remove_file() {
    local name=$1 base manifest tmp oldp oldv oldvn oldf
    base=$(sanitize_filename "$name") || return 1
    [[ $base == "$name" && $base == *.jar ]] || return 1
    rm -f -- "$MODS_DIR/$base" || return 1

    manifest="$MODS_DIR/$MOD_MANIFEST_NAME"
    if [[ -f $manifest ]]; then
        tmp="$manifest.tmp.$$"
        : >"$tmp" || return 1
        while IFS=$'\t' read -r oldp oldv oldvn oldf; do
            [[ -n ${oldf:-} ]] || continue
            [[ $oldf == "$base" ]] && continue
            printf '%s\t%s\t%s\t%s\n' "$oldp" "$oldv" "$oldvn" "$oldf" >>"$tmp"
        done <"$manifest"
        mv -f -- "$tmp" "$manifest" || return 1
    fi
    return 0
}

# 检查 JAR 中是否包含指定条目（unzip 或 jar 均可用）。
_mods_jar_has_entry() {
    local src=$1 pattern=$2
    if have unzip; then
        unzip -l "$src" 2>/dev/null | grep -E "$pattern" >/dev/null
    elif have jar; then
        jar tf "$src" 2>/dev/null | grep -E "$pattern" >/dev/null
    else
        # 没有解压/列举工具时无法检查，按通过处理。
        return 0
    fi
}

# 复制本地 jar 到 mods 目录。返回目标路径。
# mods_install_local <源文件> [fabric|forge|neoforge]
mods_install_local() {
    local src=$1 loader=${2:-fabric} base dest pattern label
    [[ -f $src ]] || {
        log "文件不存在: $src"
        return 1
    }
    base=$(sanitize_filename "$src") || {
        log "非法文件名"
        return 1
    }
    [[ ${base,,} == *.jar ]] || {
        log "请选择 .jar 格式的 Mod 文件"
        return 1
    }
    case $loader in
        fabric)
            label="Fabric"
            pattern='(^| )fabric\.mod\.json$'
            ;;
        forge)
            label="Forge"
            pattern='(^| )(META-INF/mods\.toml|mcmod\.info)$'
            ;;
        neoforge)
            label="NeoForge"
            pattern='(^| )META-INF/(neoforge\.)?mods\.toml$'
            ;;
        *)
            log "未知的 Mod 加载器: $loader"
            return 1
            ;;
    esac
    if ! _mods_jar_has_entry "$src" "$pattern"; then
        log "该 JAR 不包含 $label 所需的 Mod 元数据，可能不是 $label Mod"
        return 1
    fi
    dest="$MODS_DIR/$base"
    if [[ "$(cd "$(dirname "$src")" 2>/dev/null && pwd)/$base" == "$dest" ]]; then
        log "该文件已经位于 mods 目录中"
        return 1
    fi
    mkdir -p "$MODS_DIR" || return 1
    cp -f -- "$src" "$dest" || {
        log "复制 Mod 失败: $src"
        return 1
    }
    printf '%s' "$dest"
    return 0
}

# task_mods_install_local <源文件> [fabric|forge|neoforge]：在 run_task 中调用。
task_mods_install_local() {
    local src=$1 loader=${2:-fabric} dest
    progress 15 "检查 Mod 文件..."
    dest=$(mods_install_local "$src" "$loader") || return 1
    progress 100 "已安装到 $(list_cell "$dest")"
    return 0
}
