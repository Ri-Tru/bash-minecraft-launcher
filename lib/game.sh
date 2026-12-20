#!/usr/bin/env bash
# game.sh - 版本清单、原版文件下载、依赖收集与游戏启动。

MANIFEST_URL="https://piston-meta.mojang.com/mc/game/version_manifest_v2.json"
MANIFEST_MAX_AGE=3600
DEFAULT_MAVEN="https://libraries.minecraft.net/"
ASSET_OBJECT_URL="https://resources.download.minecraft.net"

# ---------------------------------------------------------------------------
# 版本清单
# ---------------------------------------------------------------------------

ensure_manifest() {
    local force=${1:-0} need=1 now mtime tmp
    mkdir -p "$CACHE_DIR" || return 1
    if [[ -s $MANIFEST_FILE && $force != 1 ]]; then
        mtime=$(stat -c %Y "$MANIFEST_FILE" 2>/dev/null || echo 0)
        now=$(date +%s)
        if [[ $mtime =~ ^[0-9]+$ ]] && (( now - mtime < MANIFEST_MAX_AGE )); then
            need=0
        fi
    fi

    if (( need )); then
        tmp="${MANIFEST_FILE}.part.$$"
        if http_fetch "$MANIFEST_URL" "$tmp"; then
            mv -f -- "$tmp" "$MANIFEST_FILE"
            log "版本清单已更新"
        else
            rm -f -- "$tmp"
            if [[ -s $MANIFEST_FILE ]]; then
                log "无法刷新版本清单，使用本地缓存"
            else
                log "无法获取版本清单: $MANIFEST_URL"
                return 1
            fi
        fi
    fi
    [[ -s $MANIFEST_FILE ]]
}

manifest_load() {
    local force=${1:-0}
    ensure_manifest "$force" || return 1
    json_load "$MANIFEST_FILE" || return 1
    json_is_array /versions || {
        log "版本清单格式异常"
        return 1
    }
    return 0
}

manifest_latest() {
    local channel=${1:-release}
    json_get "/latest/$channel"
}

manifest_len() {
    json_len /versions
}

# 输出 "<版本号>\t<类型>"，按清单顺序（新版本在前）。
manifest_list_versions() {
    local max=${1:-9999} n i count=0 id type
    n=$(json_len /versions) || return 1
    for ((i = 0; i < n && count < max; i++)); do
        id=${JV["/versions/$i/id"]:-}
        type=${JV["/versions/$i/type"]:-}
        [[ -n $id ]] || continue
        printf '%s\t%s\n' "$id" "$type"
        ((count++))
    done
}

manifest_url_for() {
    local want=$1 n i
    n=$(json_len /versions) || return 1
    for ((i = 0; i < n; i++)); do
        if [[ ${JV["/versions/$i/id"]:-} == "$want" ]]; then
            printf '%s' "${JV["/versions/$i/url"]:-}"
            return 0
        fi
    done
    return 1
}

manifest_type_for() {
    local want=$1 n i
    n=$(json_len /versions) || return 1
    for ((i = 0; i < n; i++)); do
        if [[ ${JV["/versions/$i/id"]:-} == "$want" ]]; then
            printf '%s' "${JV["/versions/$i/type"]:-release}"
            return 0
        fi
    done
    return 1
}

# ---------------------------------------------------------------------------
# 已安装版本
# ---------------------------------------------------------------------------

installed_versions() {
    local dir id
    shopt -s nullglob
    for dir in "$VERSIONS_DIR"/*/; do
        [[ -d $dir ]] || continue
        id=${dir%/}
        id=${id##*/}
        if [[ -f "$VERSIONS_DIR/$id/$id.json" ]]; then
            printf '%s\n' "$id"
        fi
    done
    shopt -u nullglob
}

# 判断版本 JSON 使用的 Mod 加载器: fabric / forge / neoforge / vanilla。
# 输出加载器名称；版本 JSON 不存在时返回 1。
version_loader() {
    local id=${1:-} file n i name main lname
    valid_version_id "$id" || return 1
    file="$VERSIONS_DIR/$id/$id.json"
    [[ -f $file ]] || return 1
    json_load "$file" || return 1

    main=$(json_get /mainClass || true)
    if [[ $main == *fabric* || $main == *KnotClient* ]]; then
        printf 'fabric'
        return 0
    fi

    n=$(json_len /libraries 2>/dev/null) || n=0
    for ((i = 0; i < n; i++)); do
        name=${JV["/libraries/$i/name"]:-}
        case $name in
            net.fabricmc:fabric-loader:*)
                printf 'fabric'
                return 0
                ;;
            net.neoforged:*)
                printf 'neoforge'
                return 0
                ;;
            net.minecraftforge:*)
                printf 'forge'
                return 0
                ;;
        esac
    done

    lname=${id,,}
    if [[ $lname == *neoforge* ]]; then
        printf 'neoforge'
    elif [[ $lname == *fabric* ]]; then
        printf 'fabric'
    elif [[ $lname == *forge* ]]; then
        printf 'forge'
    else
        printf 'vanilla'
    fi
    return 0
}

is_fabric_version() {
    [[ $(version_loader "${1:-}") == fabric ]]
}

installed_fabric_versions() {
    local id
    while IFS= read -r id; do
        [[ -n $id ]] || continue
        if is_fabric_version "$id"; then
            printf '%s\n' "$id"
        fi
    done < <(installed_versions)
}

# 判断是否为未继承其它版本的“原版”版本。
is_vanilla_version() {
    local id=$1 file parent
    valid_version_id "$id" || return 1
    file="$VERSIONS_DIR/$id/$id.json"
    [[ -f $file ]] || return 1
    json_load "$file" || return 1
    parent=$(json_get /inheritsFrom || true)
    [[ -z $parent ]]
}

fabric_loader_of() {
    local id=$1 file n i name
    valid_version_id "$id" || return 1
    file="$VERSIONS_DIR/$id/$id.json"
    [[ -f $file ]] || return 1
    json_load "$file" || return 1
    n=$(json_len /libraries 2>/dev/null) || return 1
    for ((i = 0; i < n; i++)); do
        name=${JV["/libraries/$i/name"]:-}
        if [[ $name == net.fabricmc:fabric-loader:* ]]; then
            printf '%s' "${name#net.fabricmc:fabric-loader:}"
            return 0
        fi
    done
    return 1
}

# 版本继承链的顶端（原版版本号）。
version_base() {
    version_chain "$1" || return 1
    printf '%s' "${VERSION_CHAIN[0]}"
}

# 继承链，base 在前，子版本在后。
version_chain() {
    local cur=${1:-} parent file count=0
    VERSION_CHAIN=()
    while :; do
        valid_version_id "$cur" || {
            log "非法版本号: ${cur:-<空>}"
            return 1
        }
        file="$VERSIONS_DIR/$cur/$cur.json"
        [[ -f $file ]] || {
            log "未找到版本 JSON: $file"
            return 1
        }
        VERSION_CHAIN=("$cur" "${VERSION_CHAIN[@]}")
        json_load "$file" || return 1
        parent=$(json_get /inheritsFrom || true)
        [[ -n $parent ]] || break
        (( count++ ))
        if (( count > 12 )); then
            log "版本继承层级过深: $1"
            return 1
        fi
        cur=$parent
    done
    return 0
}

# ---------------------------------------------------------------------------
# 规则判断（os / features / versionRange）
# ---------------------------------------------------------------------------

_version_ge() {
    local a=${1:-} b=${2:-}
    [[ $a == "$b" ]] && return 0
    [[ $(printf '%s\n%s\n' "$b" "$a" | sort -V 2>/dev/null | head -n 1) == "$b" ]]
}

_version_le() {
    local a=${1:-} b=${2:-}
    [[ $a == "$b" ]] && return 0
    [[ $(printf '%s\n%s\n' "$b" "$a" | sort -V 2>/dev/null | head -n 1) == "$a" ]]
}

# rules_allow <含 rules 字段的对象路径>
# 返回 0 表示允许，1 表示禁止。
rules_allow() {
    local base=$1 rn i rp action result=0 cond_ok key wanted actual
    local name_regex version_regex

    if ! json_is_array "$base/rules"; then
        return 0
    fi
    rn=$(json_len "$base/rules")
    (( rn == 0 )) && return 0

    for ((i = 0; i < rn; i++)); do
        rp="$base/rules/$i"
        cond_ok=1

        if json_has "$rp/os/name"; then
            [[ ${JV["$rp/os/name"]:-} == "$OS_NAME" ]] || cond_ok=0
        fi
        if (( cond_ok )) && json_has "$rp/os/arch"; then
            [[ ${JV["$rp/os/arch"]:-} == "$OS_ARCH" ]] || cond_ok=0
        fi
        if (( cond_ok )) && json_has "$rp/os/version"; then
            version_regex=${JV["$rp/os/version"]:-}
            if [[ -z ${OS_VERSION:-} ]] || ! [[ $OS_VERSION =~ $version_regex ]]; then
                cond_ok=0
            fi
        fi
        if (( cond_ok )) && [[ ${JT["$rp/os/versionRange"]:-} == o ]]; then
            if json_has "$rp/os/versionRange/min"; then
                _version_ge "$OS_VERSION" "${JV["$rp/os/versionRange/min"]:-}" || cond_ok=0
            fi
            if (( cond_ok )) && json_has "$rp/os/versionRange/max"; then
                _version_le "$OS_VERSION" "${JV["$rp/os/versionRange/max"]:-}" || cond_ok=0
            fi
        fi
        if (( cond_ok )) && [[ ${JT["$rp/features"]:-} == o ]]; then
            while IFS=$'\t' read -r key _; do
                wanted=${JV["$rp/features/$key"]:-0}
                # 启动器不启用以下 feature，均按 false 处理。
                case $key in
                    has_custom_resolution|is_demo_user|has_quick_plays_support|is_quick_play_singleplayer|is_quick_play_multiplayer|is_quick_play_realms)
                        actual=0
                        ;;
                    *)
                        actual=0
                        ;;
                esac
                if [[ $actual != "$wanted" ]]; then
                    cond_ok=0
                    break
                fi
            done < <(json_children "$rp/features")
        fi

        if (( cond_ok )); then
            action=${JV["$rp/action"]:-}
            if [[ $action == allow ]]; then
                result=1
            elif [[ $action == disallow ]]; then
                result=0
            fi
        fi
    done

    (( result == 1 ))
}

# ---------------------------------------------------------------------------
# 元数据收集：合并继承链、筛选库与参数
# ---------------------------------------------------------------------------

# 供 build_launch_command 与调用方使用
VER_ID=""
VER_MAIN_CLASS=""
VER_TYPE=""
VER_JAVA_MAJOR=8
VER_ASSET_INDEX_ID=""
VER_ASSET_INDEX_URL=""
VER_ASSET_INDEX_SHA1=""
VER_CLIENT_URL=""
VER_CLIENT_SHA1=""
VER_HAS_JVM_ARGS=0
VER_GAME_ARGS=()
VER_JVM_ARGS=()
VER_CP_LIBS=()
VER_NATIVE_JARS=()
VER_NATIVES_DIR=""
VER_CLIENT_JAR=""
VER_GAME_ASSETS=""
DL_URL=()
DL_PATH=()
DL_SHA1=()
DL_LABEL=()
VERSION_CHAIN=()
_COLLECTED_ARGS=()
LAUNCH_ARGS=()
VER_JAVA_BIN=""

declare -gA DL_SEEN=() CP_SEEN=() NAT_SEEN=()

# maven 坐标 -> 相对路径
maven_to_relpath() {
    local coord=$1 ext="" classifier="" group artifact version extra
    if [[ $coord == *@* ]]; then
        ext=${coord##*@}
        coord=${coord%@*}
    fi
    IFS=':' read -r group artifact version classifier extra <<<"$coord"
    if [[ -z $group || -z $artifact || -z $version ]]; then
        return 1
    fi
    local group_path=${group//./\/}
    local fname
    if [[ -n $classifier ]]; then
        fname="$artifact-$version-$classifier.${ext:-jar}"
    else
        fname="$artifact-$version.${ext:-jar}"
    fi
    printf '%s/%s/%s/%s' "$group_path" "$artifact" "$version" "$fname"
}

_register_download() {
    local url=$1 path=$2 sha1=${3:-} label=${4:-}
    [[ -n $url && -n $path ]] || return 1
    [[ -n ${DL_SEEN[$path]+x} ]] && return 0
    DL_SEEN["$path"]=1
    DL_URL+=("$url")
    DL_PATH+=("$path")
    DL_SHA1+=("$sha1")
    DL_LABEL+=("${label:-${path##*/}}")
}

_add_cp() {
    local path=$1
    [[ -n ${CP_SEEN[$path]+x} ]] && return 0
    CP_SEEN["$path"]=1
    VER_CP_LIBS+=("$path")
}

_add_native() {
    local path=$1
    [[ -n ${NAT_SEEN[$path]+x} ]] && return 0
    NAT_SEEN["$path"]=1
    VER_NATIVE_JARS+=("$path")
}

# 处理单个 library 对象
_process_library() {
    local lp=$1 name natkey rel npath nurl nsha repo apath aurl asha has_downloads

    rules_allow "$lp" || return 0

    name=$(json_get "$lp/name" || true)
    repo=$(json_get "$lp/url" || true)
    repo=${repo:-$DEFAULT_MAVEN}
    [[ $repo == */ ]] || repo+="/"

    # 旧版本的原生库：从 downloads.classifiers 中选择当前系统对应的 jar。
    natkey=$(json_get "$lp/natives/$OS_NAME" || true)
    if [[ -n $natkey ]]; then
        natkey=${natkey//'${arch}'/$ARCH_BITS}
        if npath=$(json_get "$lp/downloads/classifiers/$natkey/path"); then
            safe_relative_path "$npath" || {
                log "不安全的本地库路径: $npath"
                return 1
            }
            nurl=$(json_get "$lp/downloads/classifiers/$natkey/url" || true)
            nsha=$(json_get "$lp/downloads/classifiers/$natkey/sha1" || true)
            if [[ -z $nurl ]]; then
                nurl="${repo}${npath}"
            fi
            local nabs="$MC_LIB_DIR/$npath"
            _register_download "$nurl" "$nabs" "$nsha" "本地库 $(basename "$nabs")" || return 1
            _add_native "$nabs"
        else
            log "库 $name 缺少原生 classifier $natkey"
            return 1
        fi
    fi

    has_downloads=0
    [[ ${JT["$lp/downloads"]:-} == o ]] && has_downloads=1

    apath=""
    aurl=""
    asha=""
    if json_get "$lp/downloads/artifact/path" >/dev/null; then
        apath=$(json_get "$lp/downloads/artifact/path")
        aurl=$(json_get "$lp/downloads/artifact/url" || true)
        asha=$(json_get "$lp/downloads/artifact/sha1" || true)
    fi

    if [[ -z $apath ]]; then
        if (( has_downloads )); then
            # 只有 classifiers 的原生库（例如 1.8.9 的 lwjgl-platform 2.9.2）
            # 没有普通 artifact，不应凭 maven 坐标凭空构造。
            return 0
        fi
        [[ -n $name ]] || return 0
        apath=$(maven_to_relpath "$name") || {
            log "无法解析库坐标: $name"
            return 1
        }
        aurl=$(json_get "$lp/url" || true)
        aurl=${aurl:-$DEFAULT_MAVEN}
        [[ $aurl == */ ]] || aurl+="/"
        aurl="${aurl}${apath}"
        asha=$(json_get "$lp/sha1" || true)
    fi

    [[ -n $apath ]] || return 0
    safe_relative_path "$apath" || {
        log "不安全的库路径: $apath"
        return 1
    }
    if [[ -z $aurl ]]; then
        aurl="${repo}${apath}"
    fi
    local abs="$MC_LIB_DIR/$apath"
    _register_download "$aurl" "$abs" "$asha" "依赖库 $(basename "$abs")" || {
        log "库缺少下载地址: $name"
        return 1
    }
    _add_cp "$abs"
    return 0
}

# 从 arguments 数组收集符合条件的参数到 _COLLECTED_ARGS
_collect_arg_array() {
    local ap=$1 n i item t vp vt vj vn
    _COLLECTED_ARGS=()
    n=$(json_len "$ap") || return 1
    for ((i = 0; i < n; i++)); do
        item="$ap/$i"
        t=${JT[$item]:-}
        if [[ $t == s ]]; then
            _COLLECTED_ARGS+=("${JV[$item]}")
        elif [[ $t == o ]]; then
            if rules_allow "$item"; then
                vp="$item/value"
                vt=${JT[$vp]:-}
                if [[ $vt == s ]]; then
                    _COLLECTED_ARGS+=("${JV[$vp]}")
                elif [[ $vt == a ]]; then
                    vn=$(json_len "$vp")
                    for ((vj = 0; vj < vn; vj++)); do
                        [[ ${JT["$vp/$vj"]:-} == s ]] && _COLLECTED_ARGS+=("${JV["$vp/$vj"]}")
                    done
                fi
            fi
        fi
    done
    return 0
}

# 合并继承链，填充 VER_* 与 DL_* 全局变量。不会修改 config。
prepare_version_metadata() {
    local id=$1 vid file m ln li lp legacy_args bits

    valid_version_id "$id" || {
        log "非法版本号: $id"
        return 1
    }
    version_chain "$id" || return 1

    VER_ID=$id
    VER_MAIN_CLASS=""
    VER_TYPE=""
    VER_JAVA_MAJOR=""
    VER_ASSET_INDEX_ID=""
    VER_ASSET_INDEX_URL=""
    VER_ASSET_INDEX_SHA1=""
    VER_CLIENT_URL=""
    VER_CLIENT_SHA1=""
    VER_HAS_JVM_ARGS=0
    VER_GAME_ARGS=()
    VER_JVM_ARGS=()
    VER_CP_LIBS=()
    VER_NATIVE_JARS=()
    DL_URL=()
    DL_PATH=()
    DL_SHA1=()
    DL_LABEL=()
    DL_SEEN=()
    CP_SEEN=()
    NAT_SEEN=()
    _COLLECTED_ARGS=()

    for vid in "${VERSION_CHAIN[@]}"; do
        file="$VERSIONS_DIR/$vid/$vid.json"
        json_load "$file" || return 1

        m=$(json_get /mainClass || true)
        [[ -n $m ]] && VER_MAIN_CLASS=$m

        m=$(json_get /type || true)
        [[ -n $m ]] && VER_TYPE=$m

        if json_get /assetIndex/id >/dev/null; then
            m=$(json_get /assetIndex/id)
            if [[ ! $m =~ ^[A-Za-z0-9._+-]+$ ]]; then
                log "不安全的资源索引 ID: $m"
                return 1
            fi
            VER_ASSET_INDEX_ID=$m
            VER_ASSET_INDEX_URL=$(json_get /assetIndex/url || true)
            VER_ASSET_INDEX_SHA1=$(json_get /assetIndex/sha1 || true)
        fi

        if json_get /downloads/client/url >/dev/null; then
            VER_CLIENT_URL=$(json_get /downloads/client/url)
            VER_CLIENT_SHA1=$(json_get /downloads/client/sha1 || true)
        fi

        if json_get /javaVersion/majorVersion >/dev/null; then
            m=$(json_get /javaVersion/majorVersion)
            [[ $m =~ ^[0-9]+$ ]] && VER_JAVA_MAJOR=$m
        fi

        # libraries
        ln=0
        if json_is_array /libraries; then
            ln=$(json_len /libraries)
        fi
        for ((li = 0; li < ln; li++)); do
            _process_library "/libraries/$li" || return 1
        done

        # game arguments
        if json_is_array /arguments/game; then
            _collect_arg_array /arguments/game || return 1
            VER_GAME_ARGS+=("${_COLLECTED_ARGS[@]}")
        elif legacy_args=$(json_get /minecraftArguments 2>/dev/null); then
            # 旧版本（<= 1.12）使用空白分隔的 minecraftArguments 字符串
            read -r -a bits <<<"$legacy_args"
            VER_GAME_ARGS+=("${bits[@]}")
        fi

        # JVM arguments
        if json_is_array /arguments/jvm; then
            VER_HAS_JVM_ARGS=1
            _collect_arg_array /arguments/jvm || return 1
            VER_JVM_ARGS+=("${_COLLECTED_ARGS[@]}")
        fi
    done

    VER_NATIVES_DIR="$VERSIONS_DIR/$id/natives"
    VER_CLIENT_JAR="$VERSIONS_DIR/$id/$id.jar"
    VER_GAME_ASSETS=""
    if [[ -n $VER_ASSET_INDEX_ID ]]; then
        VER_GAME_ASSETS="$ASSETS_DIR/virtual/$VER_ASSET_INDEX_ID"
    fi
    [[ -n $VER_JAVA_MAJOR ]] || VER_JAVA_MAJOR=8
    [[ -n $VER_TYPE ]] || VER_TYPE="release"

    [[ -n $VER_MAIN_CLASS ]] || {
        log "版本 $id 缺少 mainClass"
        return 1
    }
    [[ -n $VER_CLIENT_URL ]] || {
        log "版本 $id 缺少客户端下载信息"
        return 1
    }

    _register_download "$VER_CLIENT_URL" "$VER_CLIENT_JAR" "$VER_CLIENT_SHA1" "客户端 $id.jar" || return 1
    return 0
}

# 生成缺失文件下载清单: <url>\t<路径>\t<sha1>\t<名称>
write_missing_downloads() {
    local list=$1 i
    : >"$list" || return 1
    for ((i = 0; i < ${#DL_PATH[@]}; i++)); do
        _queue_if_needed "${DL_URL[$i]}" "${DL_PATH[$i]}" "${DL_SHA1[$i]}" "${DL_LABEL[$i]}" "$list" || return 1
    done
    return 0
}

_queue_if_needed() {
    local url=$1 dest=$2 sha1=${3:-} label=${4:-$2} list=$5 sha_field
    if [[ -f $dest ]]; then
        if [[ -z $sha1 ]] || verify_sha1 "$dest" "$sha1"; then
            return 0
        fi
        log "本地文件校验失败，将重新下载: $dest"
    fi
    sha_field=$sha1
    [[ -n $sha_field ]] || sha_field="-"
    printf '%s\t%s\t%s\t%s\n' "$url" "$dest" "$sha_field" "$label" >>"$list"
}

# ---------------------------------------------------------------------------
# Java 与启动
# ---------------------------------------------------------------------------

resolve_java_bin() {
    local candidate=${CFG_JAVA:-java}
    if [[ $candidate == */* ]]; then
        [[ -x $candidate ]] || return 1
        VER_JAVA_BIN=$candidate
    else
        VER_JAVA_BIN=$(command -v "$candidate" 2>/dev/null) || return 1
    fi
    [[ -n $VER_JAVA_BIN ]]
}

java_major_of() {
    local java=$1 line ver major
    line=$("$java" -version 2>&1 | head -n 1)
    [[ $line == *\"*\"* ]] || return 1
    ver=${line#*\"}
    ver=${ver%%\"*}
    if [[ $ver == 1.* ]]; then
        major=${ver#1.}
        major=${major%%.*}
    else
        major=${ver%%.*}
    fi
    [[ $major =~ ^[0-9]+$ ]] || return 1
    printf '%s' "$major"
}

check_java() {
    local required=${VER_JAVA_MAJOR:-8} major
    resolve_java_bin || {
        log "找不到 Java: ${CFG_JAVA:-java}。请在设置中填写可用的 Java 路径。"
        return 1
    }
    major=$(java_major_of "$VER_JAVA_BIN") || {
        log "无法识别 Java 版本: $VER_JAVA_BIN"
        return 1
    }
    log "Java: $VER_JAVA_BIN (major $major)，版本要求 >= $required"
    if (( major < required )); then
        log "当前 Java 版本过低：需要 Java $required 或更高版本，检测到 Java $major。请在设置中更换 Java。"
        return 1
    fi
    return 0
}

_substitute_placeholders() {
    local s=$1 cp=$2
    s=${s//'${auth_player_name}'/${ACCOUNT_NAME:-$CFG_USERNAME}}
    s=${s//'${version_name}'/$VER_ID}
    s=${s//'${game_directory}'/$GAME_DIR}
    s=${s//'${assets_root}'/$ASSETS_DIR}
    s=${s//'${assets_index_name}'/${VER_ASSET_INDEX_ID:-legacy}}
    s=${s//'${auth_uuid}'/${ACCOUNT_UUID:-}}
    s=${s//'${auth_access_token}'/${ACCOUNT_ACCESS_TOKEN:-0}}
    s=${s//'${auth_session}'/${ACCOUNT_ACCESS_TOKEN:-0}}
    s=${s//'${clientid}'/${ACCOUNT_CLIENT_ID:-0}}
    s=${s//'${auth_xuid}'/${ACCOUNT_XUID:-}}
    s=${s//'${user_type}'/${ACCOUNT_USER_TYPE:-legacy}}
    s=${s//'${version_type}'/${VER_TYPE:-release}}
    s=${s//'${user_properties}'/\{\}}
    s=${s//'${natives_directory}'/$VER_NATIVES_DIR}
    s=${s//'${launcher_name}'/$APP_ID}
    s=${s//'${launcher_version}'/$APP_VERSION}
    s=${s//'${classpath}'/$cp}
    s=${s//'${game_assets}'/${VER_GAME_ASSETS:-$ASSETS_DIR/virtual/${VER_ASSET_INDEX_ID:-legacy}}}
    s=${s//'${library_directory}'/$MC_LIB_DIR}
    s=${s//'${classpath_separator}'/:}
    s=${s//'${primary_jar}'/$VER_CLIENT_JAR}
    s=${s//'${resolution_width}'/854}
    s=${s//'${resolution_height}'/480}
    s=${s//'${profile_name}'/$VER_ID}
    printf '%s' "$s"
}

# 根据 prepare_version_metadata 的结果构建完整命令到 LAUNCH_ARGS
build_launch_command() {
    local cp arg i
    local -a cp_parts=()

    if (( ${#VER_CP_LIBS[@]} == 0 )); then
        log "没有可用的依赖库"
        return 1
    fi
    cp_parts=("${VER_CP_LIBS[@]}" "$VER_CLIENT_JAR")
    cp=$(IFS=:; printf '%s' "${cp_parts[*]}")
    # 兼容直接调用 build_launch_command 的测试/旧调用方；正常启动前由
    # account_prepare_for_launch 填好 ACCOUNT_*。
    if [[ -z ${ACCOUNT_NAME:-} ]]; then
        ACCOUNT_NAME=$CFG_USERNAME
        ACCOUNT_UUID=${LAUNCH_UUID:-$(offline_uuid "$CFG_USERNAME")} || {
            log "无法生成离线 UUID"
            return 1
        }
        ACCOUNT_ACCESS_TOKEN=0
        ACCOUNT_USER_TYPE=legacy
        ACCOUNT_XUID=""
        ACCOUNT_CLIENT_ID=0
    fi

    LAUNCH_ARGS=("$VER_JAVA_BIN" "-Xms${CFG_MEMORY}M" "-Xmx${CFG_MEMORY}M")
    if (( VER_HAS_JVM_ARGS )); then
        for arg in "${VER_JVM_ARGS[@]}"; do
            LAUNCH_ARGS+=("$(_substitute_placeholders "$arg" "$cp")")
        done
    else
        LAUNCH_ARGS+=(
            "-Djava.library.path=$VER_NATIVES_DIR"
            "-Dminecraft.launcher.brand=$APP_ID"
            "-Dminecraft.launcher.version=$APP_VERSION"
            "-cp" "$cp"
        )
    fi
    LAUNCH_ARGS+=("$VER_MAIN_CLASS")
    for arg in "${VER_GAME_ARGS[@]}"; do
        LAUNCH_ARGS+=("$(_substitute_placeholders "$arg" "$cp")")
    done
    return 0
}

_quote_command() {
    local part
    for part in "$@"; do
        printf '%q ' "$part"
    done
    printf '\n'
}

# 命令日志/调试文件使用：隐藏 Microsoft 访问令牌，避免令牌写入明文日志。
_quote_command_redacted() {
    local part
    if [[ ${ACCOUNT_ACCESS_TOKEN:-0} == "0" || -z ${ACCOUNT_ACCESS_TOKEN:-} ]]; then
        _quote_command "$@"
        return 0
    fi
    local mask_next=0
    for part in "$@"; do
        if (( mask_next )); then
            printf '<redacted> '
            mask_next=0
            continue
        fi
        case $part in
            --accessToken|--session)
                printf '%s ' "$part"
                mask_next=1
                ;;
            --accessToken=*|--session=*)
                printf '%s=<redacted> ' "${part%%=*}"
                ;;
            *)
                printf '%q ' "$part"
                ;;
        esac
    done
    printf '\n'
}

write_launch_command_file() {
    local file=$1
    {
        printf '版本: %s\n' "$VER_ID"
        printf 'Java: %s\n' "$VER_JAVA_BIN"
        printf '命令:\n'
        _quote_command_redacted "${LAUNCH_ARGS[@]}"
    } >"$file"
}

extract_natives() {
    local dest=$1 jar
    shift || true
    rm -rf -- "$dest" || return 1
    mkdir -p "$dest/java" "$dest/jna" "$dest/lwjgl" "$dest/netty" || return 1
    for jar in "$@"; do
        [[ -f $jar ]] || {
            log "缺少原生库: $jar"
            return 1
        }
        if have unzip; then
            unzip -oq "$jar" -d "$dest" >/dev/null 2>&1 || {
                log "解压失败: $jar"
                return 1
            }
        elif have jar; then
            (cd "$dest" && jar xf "$jar") >/dev/null 2>&1 || {
                log "解压失败: $jar"
                return 1
            }
        else
            log "缺少解压工具: 需要 unzip 或 jar"
            return 1
        fi
    done
    return 0
}

# task_launch <版本号> [dry_run]
# dry_run=1 只生成命令文件，不下载、不启动。
task_launch() {
    local id=$1 dry=${2:-0}
    local list total i game_log stamp pid part
    local -a launch_cmd=()

    valid_version_id "$id" || {
        log "非法版本号: $id"
        return 1
    }
    progress 2 "检查版本 $id ..."
    prepare_version_metadata "$id" || return 1

    progress 4 "检查 Java 运行环境..."
    check_java || return 1
    if ! account_prepare_for_launch; then
        return 1
    fi
    if [[ ${CFG_ACCOUNT_TYPE:-offline} == microsoft ]]; then
        log "微软账号: $ACCOUNT_NAME ($ACCOUNT_UUID)"
    else
        log "离线账号: $ACCOUNT_NAME ($ACCOUNT_UUID)"
    fi
    build_launch_command || return 1

    if [[ $dry == 1 ]]; then
        write_launch_command_file "$LOG_DIR/last-launch-command.txt" || return 1
        log "已生成启动命令: $LOG_DIR/last-launch-command.txt"
        progress 100 "启动命令已生成"
        return 0
    fi

    # 下载缺失的客户端、依赖库、Fabric 库、原生库
    list="$CACHE_DIR/.launch-dl.$$.$RANDOM.tsv"
    write_missing_downloads "$list" || {
        rm -f -- "$list"
        return 1
    }
    total=$(wc -l <"$list" 2>/dev/null | tr -d ' ')
    [[ $total =~ ^[0-9]+$ ]] || total=0
    if (( total > 0 )); then
        progress 5 "发现 $total 个缺失文件，开始下载..."
        if ! download_pool "$list" "$CFG_THREADS" 5 75 "下载游戏依赖"; then
            rm -f -- "$list"
            return 1
        fi
    else
        progress 80 "游戏依赖完整"
    fi
    rm -f -- "$list"

    progress 84 "准备本地库目录..."
    if (( ${#VER_NATIVE_JARS[@]} > 0 )); then
        if ! extract_natives "$VER_NATIVES_DIR" "${VER_NATIVE_JARS[@]}"; then
            return 1
        fi
    else
        rm -rf -- "$VER_NATIVES_DIR" || return 1
        mkdir -p "$VER_NATIVES_DIR/java" "$VER_NATIVES_DIR/jna" \
            "$VER_NATIVES_DIR/lwjgl" "$VER_NATIVES_DIR/netty" || return 1
    fi
    # 所有依赖已下载并校验；再构建一次以确保路径一致
    build_launch_command || return 1
    launch_cmd=("${LAUNCH_ARGS[@]}")

    stamp=$(date +%Y%m%d-%H%M%S)
    game_log="$LOG_DIR/game-$stamp-$$.log"
    {
        printf '=== %s ===\n' "$APP_NAME"
        printf '时间: %s\n' "$(date '+%F %T')"
        printf '版本: %s\n' "$id"
        printf '账号: %s\n' "$(ms_account_display_name)"
        printf 'Java: %s\n' "$VER_JAVA_BIN"
        printf '命令:\n'
        _quote_command_redacted "${launch_cmd[@]}"
        printf '\n--- 游戏输出 ---\n'
    } >"$game_log" || {
        log "无法创建游戏日志: $game_log"
        return 1
    }
    ln -sfn "$(basename "$game_log")" "$LATEST_GAME_LOG" 2>/dev/null || true
    printf '%s\n' "$game_log" >"$LOG_DIR/latest-game.name"

    progress 90 "启动游戏进程..."
    # 与官方启动器一致，让 Java 以游戏目录为工作目录运行；
    # 这样游戏在解析 --gameDir 之前写入的相对路径（日志、部分 Mod 配置）也会落在游戏目录内。
    if have nohup; then
        (
            cd -- "$GAME_DIR" || exit 1
            exec nohup "${launch_cmd[@]}" >>"$game_log" 2>&1 </dev/null
        ) &
    else
        (
            cd -- "$GAME_DIR" || exit 1
            exec "${launch_cmd[@]}" >>"$game_log" 2>&1 </dev/null
        ) &
    fi
    pid=$!
    printf '%s\n' "$pid" >"$LOG_DIR/latest-game.pid"
    log "已启动 Java 进程 PID $pid，日志: $game_log"

    progress 94 "等待游戏窗口（PID $pid）..."
    sleep 3
    if kill -0 "$pid" 2>/dev/null; then
        log "Minecraft 已启动且进程存活"
        progress 100 "Minecraft 已启动 (PID $pid)"
        return 0
    fi

    log "游戏进程提前退出，日志末尾:"
    tail -n 35 "$game_log" >>"$CURRENT_LOG" 2>/dev/null || true
    progress 100 "游戏进程提前退出"
    return 1
}

# ---------------------------------------------------------------------------
# 版本安装
# ---------------------------------------------------------------------------

# 下载资源索引中的对象
_download_assets() {
    local asset_list=$1
    local akey abase ahash adest

    while IFS=$'\t' read -r akey _; do
        [[ -n $akey ]] || continue
        abase="/objects/$akey"
        ahash=${JV["$abase/hash"]:-}
        if [[ ! $ahash =~ ^[0-9a-fA-F]{40}$ ]]; then
            log "资源索引项缺少有效 hash: $akey"
            return 1
        fi
        adest="$ASSETS_DIR/objects/${ahash:0:2}/$ahash"
        _queue_if_needed "$ASSET_OBJECT_URL/${ahash:0:2}/$ahash" "$adest" "$ahash" \
            "资源 ${ahash:0:8}" "$asset_list" || return 1
    done < <(json_children /objects)
    return 0
}

# 将虚拟资源映射到虚拟目录/游戏 resources 目录
_copy_virtual_assets() {
    local index_id=$1 dest=$2
    local akey aname abase ahash src dst
    while IFS=$'\t' read -r akey _; do
        [[ -n $akey ]] || continue
        aname=$(json_unescape_pointer "$akey")
        safe_relative_path "$aname" || continue
        abase="/objects/$akey"
        ahash=${JV["$abase/hash"]:-}
        src="$ASSETS_DIR/objects/${ahash:0:2}/$ahash"
        [[ -f $src ]] || continue
        dst="$dest/$aname"
        [[ -f $dst ]] && continue
        mkdir -p "$(dirname "$dst")" || continue
        cp -f -- "$src" "$dst" 2>/dev/null || true
    done < <(json_children /objects)
    return 0
}

# task_install_version <版本号>
task_install_version() {
    local id=$1 ver_url vdir json_file tmp list total
    local index_id index_path index_file idx_sha idx_url
    local virtual=0 mapres=0 asset_list

    valid_version_id "$id" || {
        log "非法版本号: $id"
        return 1
    }
    progress 1 "读取 Mojang 版本清单..."
    manifest_load || return 1

    ver_url=$(manifest_url_for "$id") || {
        log "版本清单中不存在版本: $id"
        return 1
    }
    vdir="$VERSIONS_DIR/$id"
    json_file="$vdir/$id.json"
    mkdir -p "$vdir" || return 1

    progress 3 "下载版本描述文件 $id.json..."
    tmp="$json_file.part.$$"
    if http_fetch "$ver_url" "$tmp"; then
        if ! json_load "$tmp"; then
            rm -f -- "$tmp"
            return 1
        fi
        if [[ $(json_get /id || true) != "$id" ]]; then
            log "版本 JSON 的 id 与请求不一致"
            rm -f -- "$tmp"
            return 1
        fi
        mv -f -- "$tmp" "$json_file" || return 1
        log "已更新版本 JSON: $json_file"
    else
        rm -f -- "$tmp"
        if [[ -f $json_file ]]; then
            log "无法下载版本 JSON，使用已有文件: $json_file"
        else
            log "无法下载版本 JSON: $ver_url"
            return 1
        fi
    fi

    progress 5 "分析版本 $id 的依赖..."
    prepare_version_metadata "$id" || return 1

    progress 7 "整理需要下载的文件..."
    list="$CACHE_DIR/.install-dl.$$.$RANDOM.tsv"
    write_missing_downloads "$list" || {
        rm -f -- "$list"
        return 1
    }
    total=$(wc -l <"$list" 2>/dev/null | tr -d ' ')
    [[ $total =~ ^[0-9]+$ ]] || total=0
    if (( total > 0 )); then
        progress 8 "下载客户端与依赖库 ($total 个文件)..."
        if ! download_pool "$list" "$CFG_THREADS" 8 58 "下载客户端与依赖库"; then
            rm -f -- "$list"
            return 1
        fi
    else
        progress 66 "客户端与依赖库已完整"
    fi
    rm -f -- "$list"

    # 资源索引与资源对象
    index_id=$VER_ASSET_INDEX_ID
    if [[ -n $index_id && -n $VER_ASSET_INDEX_URL ]]; then
        if [[ ! $index_id =~ ^[A-Za-z0-9._+-]+$ ]]; then
            log "非法资源索引 ID: $index_id"
            return 1
        fi
        index_path="$ASSETS_DIR/indexes/$index_id.json"
        progress 68 "下载资源索引 $index_id..."
        download_verified "$VER_ASSET_INDEX_URL" "$index_path" "$VER_ASSET_INDEX_SHA1" \
            "资源索引 $index_id" || return 1
        json_load "$index_path" || return 1

        asset_list="$CACHE_DIR/.assets-dl.$$.$RANDOM.tsv"
        : >"$asset_list" || {
            log "无法创建资源下载清单: $asset_list"
            return 1
        }
        _download_assets "$asset_list" || {
            rm -f -- "$asset_list"
            return 1
        }
        total=$(wc -l <"$asset_list" 2>/dev/null | tr -d ' ')
        [[ $total =~ ^[0-9]+$ ]] || total=0
        progress 71 "整理资源文件 ($total 个待下载)..."
        if ! download_pool "$asset_list" "$CFG_THREADS" 71 25 "下载游戏资源"; then
            rm -f -- "$asset_list"
            return 1
        fi
        rm -f -- "$asset_list"

        virtual=${JV[/virtual]:-0}
        mapres=${JV[/map_to_resources]:-0}
        if [[ $virtual == 1 || $mapres == 1 ]]; then
            progress 97 "复制旧版虚拟资源..."
            if [[ $virtual == 1 ]]; then
                mkdir -p "$ASSETS_DIR/virtual/$index_id"
                _copy_virtual_assets "$index_id" "$ASSETS_DIR/virtual/$index_id"
            fi
            if [[ $mapres == 1 ]]; then
                mkdir -p "$GAME_DIR/resources"
                _copy_virtual_assets "$index_id" "$GAME_DIR/resources"
            fi
            # 载入版本元数据，后续继续使用它的资源路径
            prepare_version_metadata "$id" >/dev/null 2>&1 || true
        fi
    elif [[ -n $index_id ]]; then
        log "资源索引 $index_id 缺少下载地址，跳过资源下载"
    else
        progress 96 "该版本没有资源索引，跳过"
    fi

    : >"$vdir/.complete" 2>/dev/null || true
    progress 100 "Minecraft $id 安装完成"
    return 0
}
