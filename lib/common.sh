#!/usr/bin/env bash
# common.sh - 通用工具：配置、路径、日志、网络下载、JSON 读取。
# 该文件由 minecraft-launcher.sh 通过 source 加载，不单独执行。

APP_NAME="Bash Minecraft Launcher"
APP_ID="bash-minecraft-launcher"
APP_VERSION="1.0.0"

# 这些变量由入口脚本在 source 前设置：
#   MODULE_DIR   本仓库 lib/ 目录的绝对路径
#   DATA_ROOT    启动器数据目录
#   CONFIG_FILE  配置文件路径

# ---------------------------------------------------------------------------
# 输出与日志
# ---------------------------------------------------------------------------

log() {
    local line
    line="[$(date '+%F %T')] $*"
    if [[ -n ${CURRENT_LOG:-} ]]; then
        printf '%s\n' "$line" >>"$CURRENT_LOG" 2>/dev/null || true
    fi
    if [[ ${LAUNCHER_DEBUG:-0} == 1 ]]; then
        printf '%s\n' "$line" >&2
    fi
}

die() {
    log "错误: $*"
    printf '%s: %s\n' "$APP_NAME" "$*" >&2
    exit 1
}

have() {
    command -v "$1" >/dev/null 2>&1
}

# 供任务函数输出进度。协议:
#   # 文本说明
#   0-100 的整数
# 使用外部 printf：Bash 内建 printf 写管道时会按块缓冲，导致 GUI 进度条长时间不更新。
PROGRESS_PRINTF=""
progress() {
    local pct=${1:-0}
    shift || true
    if ! [[ $pct =~ ^[0-9]+$ ]]; then
        pct=0
    fi
    if (( pct < 0 )); then pct=0; fi
    if (( pct > 100 )); then pct=100; fi
    if [[ -z ${PROGRESS_PRINTF:-} ]]; then
        PROGRESS_PRINTF=$(type -P printf 2>/dev/null || true)
    fi
    if [[ -n ${PROGRESS_PRINTF:-} && -x $PROGRESS_PRINTF ]]; then
        "$PROGRESS_PRINTF" '# %s\n%d\n' "$*" "$pct"
    else
        printf '# %s\n%d\n' "$*" "$pct"
    fi
}

# run_task <标题> <命令> [参数...]
# 在子 shell 中执行任务，把 progress 协议通过管道送到对话框进度窗口。
# 返回任务本身的退出状态；日志同时写入 logs/task-*.log 并更新 latest-task.log。
run_task() {
    local title=$1
    shift || true
    local stamp logfile rc
    local -a pipe_status=()

    stamp=$(date +%Y%m%d-%H%M%S)
    logfile="$LOG_DIR/task-${stamp}-$$-$RANDOM.log"
    if ! : >"$logfile" 2>/dev/null; then
        log "无法创建任务日志: $logfile"
        return 1
    fi
    ln -sfn "$(basename "$logfile")" "$LATEST_TASK_LOG" 2>/dev/null || true
    log "任务开始: $title -> $logfile"

    (
        CURRENT_LOG=$logfile
        log "== $title =="
        "$@"
    ) | gui_progress "$title"
    pipe_status=("${PIPESTATUS[@]}")
    rc=${pipe_status[0]:-1}

    if (( rc == 0 )); then
        log "任务完成: $title"
    else
        log "任务失败: $title (退出码 $rc)"
    fi
    CURRENT_LOG="$MAIN_LOG"
    return "$rc"
}

# ---------------------------------------------------------------------------
# 平台信息
# ---------------------------------------------------------------------------

detect_platform() {
    local kernel machine
    kernel=$(uname -s 2>/dev/null || echo Linux)
    machine=$(uname -m 2>/dev/null || echo x86_64)

    case $kernel in
        Linux*)  OS_NAME="linux";   OS_VERSION=$(uname -r 2>/dev/null || true) ;;
        Darwin*) OS_NAME="osx";     OS_VERSION=$(sw_vers -productVersion 2>/dev/null || uname -r) ;;
        MINGW*|MSYS*|CYGWIN*) OS_NAME="windows"; OS_VERSION=$(uname -r 2>/dev/null || true) ;;
        *)       OS_NAME="linux";   OS_VERSION=$(uname -r 2>/dev/null || true) ;;
    esac

    case $machine in
        x86_64|amd64)       OS_ARCH="x86_64"; ARCH_BITS=64 ;;
        i386|i486|i586|i686) OS_ARCH="x86";   ARCH_BITS=32 ;;
        aarch64|arm64)      OS_ARCH="arm64";  ARCH_BITS=64 ;;
        armv7*|armv8l|arm)  OS_ARCH="arm32";  ARCH_BITS=32 ;;
        *)                  OS_ARCH="$machine"; ARCH_BITS=64 ;;
    esac
}

# ---------------------------------------------------------------------------
# 配置与目录
# ---------------------------------------------------------------------------

CFG_USERNAME="Player"
CFG_MEMORY=2048
CFG_JAVA="java"
CFG_GAME_DIR=""
CFG_SELECTED_VERSION=""
CFG_THREADS=8
CFG_SETUP_DONE=0
CFG_ACCOUNT_TYPE="offline"
CFG_MS_CLIENT_ID=""

valid_username() {
    [[ $1 =~ ^[A-Za-z0-9_]{1,16}$ ]]
}

valid_version_id() {
    [[ $1 =~ ^[A-Za-z0-9._+-]+$ ]] || return 1
    [[ $1 != .* && $1 != *..* && $1 != *. ]] || return 1
    return 0
}

valid_uuid() {
    [[ ${1:-} =~ ^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$ ]]
}

set_default_paths() {
    CACHE_DIR="$DATA_ROOT/cache"
    LOG_DIR="$DATA_ROOT/logs"
    GAME_DIR="$CFG_GAME_DIR"
    VERSIONS_DIR="$GAME_DIR/versions"
    MC_LIB_DIR="$GAME_DIR/libraries"
    ASSETS_DIR="$GAME_DIR/assets"
    MODS_DIR="$GAME_DIR/mods"
    MAIN_LOG="$LOG_DIR/launcher.log"
    LATEST_TASK_LOG="$LOG_DIR/latest-task.log"
    LATEST_GAME_LOG="$LOG_DIR/latest-game.log"
    MANIFEST_FILE="$CACHE_DIR/version_manifest_v2.json"
    ACCOUNT_DIR="$DATA_ROOT/accounts"
    MS_ACCOUNT_FILE="$ACCOUNT_DIR/microsoft.conf"
}

load_config() {
    local key value line
    if [[ -f $CONFIG_FILE ]]; then
        while IFS='=' read -r key value || [[ -n ${key:-} ]]; do
            value=${value%$'\r'}
            case $key in
                username)       CFG_USERNAME=$value ;;
                memory)         CFG_MEMORY=$value ;;
                java)           CFG_JAVA=$value ;;
                game_dir)       CFG_GAME_DIR=$value ;;
                selected_version) CFG_SELECTED_VERSION=$value ;;
                threads)        CFG_THREADS=$value ;;
                setup_done)     CFG_SETUP_DONE=$value ;;
                account_type)   CFG_ACCOUNT_TYPE=$value ;;
                ms_client_id)   CFG_MS_CLIENT_ID=$value ;;
            esac
        done <"$CONFIG_FILE"
    fi

    valid_username "${CFG_USERNAME:-}" || CFG_USERNAME="Player"
    if ! [[ ${CFG_MEMORY:-} =~ ^[0-9]+$ ]] || (( CFG_MEMORY < 512 || CFG_MEMORY > 65536 )); then
        CFG_MEMORY=2048
    fi
    if ! [[ ${CFG_THREADS:-} =~ ^[0-9]+$ ]] || (( CFG_THREADS < 1 || CFG_THREADS > 16 )); then
        CFG_THREADS=8
    fi
    [[ -n ${CFG_JAVA:-} ]] || CFG_JAVA="java"
    if [[ -z ${CFG_GAME_DIR:-} || ${CFG_GAME_DIR} != /* ]]; then
        CFG_GAME_DIR="$DATA_ROOT/minecraft"
    fi
    valid_version_id "${CFG_SELECTED_VERSION:-}" || CFG_SELECTED_VERSION=""
    [[ ${CFG_SETUP_DONE:-0} == 1 ]] || CFG_SETUP_DONE=0
    [[ ${CFG_ACCOUNT_TYPE:-offline} == microsoft ]] || CFG_ACCOUNT_TYPE="offline"
    CFG_MS_CLIENT_ID=${CFG_MS_CLIENT_ID//$'\n'/}
    valid_uuid "${CFG_MS_CLIENT_ID:-}" || CFG_MS_CLIENT_ID=""

    set_default_paths
}

save_config() {
    local dir tmp
    valid_username "$CFG_USERNAME" || CFG_USERNAME="Player"
    [[ $CFG_MEMORY =~ ^[0-9]+$ ]] || CFG_MEMORY=2048
    [[ $CFG_THREADS =~ ^[0-9]+$ ]] || CFG_THREADS=8
    valid_version_id "${CFG_SELECTED_VERSION:-}" || CFG_SELECTED_VERSION=""
    [[ ${CFG_ACCOUNT_TYPE:-offline} == microsoft ]] || CFG_ACCOUNT_TYPE="offline"
    valid_uuid "${CFG_MS_CLIENT_ID:-}" || CFG_MS_CLIENT_ID=""

    # 防止异常换行破坏配置文件格式
    CFG_GAME_DIR=${CFG_GAME_DIR//$'\n'/}
    CFG_JAVA=${CFG_JAVA//$'\n'/}
    CFG_JAVA=${CFG_JAVA:-java}

    dir=$(dirname "$CONFIG_FILE")
    mkdir -p "$dir" || return 1
    tmp="$CONFIG_FILE.tmp.$$"
    {
        printf 'username=%s\n' "$CFG_USERNAME"
        printf 'memory=%s\n' "$CFG_MEMORY"
        printf 'java=%s\n' "$CFG_JAVA"
        printf 'game_dir=%s\n' "$CFG_GAME_DIR"
        printf 'selected_version=%s\n' "${CFG_SELECTED_VERSION:-}"
        printf 'threads=%s\n' "$CFG_THREADS"
        printf 'setup_done=%s\n' "$CFG_SETUP_DONE"
        printf 'account_type=%s\n' "$CFG_ACCOUNT_TYPE"
        printf 'ms_client_id=%s\n' "${CFG_MS_CLIENT_ID:-}"
    } >"$tmp" || {
        rm -f "$tmp"
        return 1
    }
    mv -f "$tmp" "$CONFIG_FILE"
    set_default_paths
    return 0
}

ensure_dirs() {
    local rc=0
    mkdir -p "$DATA_ROOT" "$CACHE_DIR" "$LOG_DIR" || rc=1
    mkdir -p "$GAME_DIR" "$VERSIONS_DIR" "$MC_LIB_DIR" "$ASSETS_DIR/indexes" \
        "$ASSETS_DIR/objects" "$MODS_DIR" || rc=1
    return $rc
}

# ---------------------------------------------------------------------------
# 字符串 / 路径安全
# ---------------------------------------------------------------------------

safe_relative_path() {
    local p=$1
    [[ -n $p ]] || return 1
    [[ $p != /* ]] || return 1
    [[ $p != *\\* ]] || return 1
    [[ $p != *$'\n'* ]] || return 1
    # 禁止任何 ".." 路径段
    local part
    local IFS='/'
    for part in $p; do
        [[ $part == ".." ]] && return 1
    done
    return 0
}

sanitize_filename() {
    local name=$1
    name=${name##*/}
    name=${name//\\/_}
    name=${name//$'\n'/}
    name=${name//$'\t'/}
    [[ -n $name && $name != "." && $name != ".." ]] || return 1
    printf '%s' "$name"
}

json_unescape_pointer() {
    local s=$1
    s=${s//'~1'/'/'}
    s=${s//'~0'/'~'}
    printf '%s' "$s"
}

# 把任意文本压成适合列表单元格的一行
list_cell() {
    local s=$1
    s=${s//$'\t'/ }
    s=${s//$'\n'/ }
    s=${s//$'\r'/ }
    printf '%s' "$s"
}

# URL 百分号编码（UTF-8 按字节处理）。
urlencode() {
    local LC_ALL=C s=${1:-} out="" c hex i
    for ((i = 0; i < ${#s}; i++)); do
        c=${s:i:1}
        case $c in
            [a-zA-Z0-9.~_-]) out+=$c ;;
            *)
                printf -v hex '%%%02X' "'$c"
                out+=$hex
                ;;
        esac
    done
    printf '%s' "$out"
}

# ---------------------------------------------------------------------------
# 哈希与 UUID
# ---------------------------------------------------------------------------

sha1_of() {
    local out
    if have sha1sum; then
        out=$(sha1sum -- "$1" 2>/dev/null) || return 1
    elif have shasum; then
        out=$(shasum -a 1 -- "$1" 2>/dev/null) || return 1
    else
        return 1
    fi
    printf '%s' "${out%% *}"
}

verify_sha1() {
    local file=$1 expected=${2:-}
    [[ -n $expected ]] || return 0
    local actual
    actual=$(sha1_of "$file") || return 1
    [[ ${actual,,} == "${expected,,}" ]]
}

offline_uuid() {
    local name=${1:-Player} hex variant_hex
    hex=$(printf 'OfflinePlayer:%s' "$name" | md5sum)
    hex=${hex%% *}
    [[ ${#hex} -eq 32 ]] || return 1
    hex="${hex:0:12}3${hex:13}"
    variant_hex=$(printf '%x' $(( (16#${hex:16:1} & 3) | 8 )))
    hex="${hex:0:16}${variant_hex}${hex:17}"
    printf '%s-%s-%s-%s-%s' "${hex:0:8}" "${hex:8:4}" "${hex:12:4}" "${hex:16:4}" "${hex:20:12}"
}

# ---------------------------------------------------------------------------
# 网络请求
# ---------------------------------------------------------------------------

USER_AGENT="$APP_ID/$APP_VERSION (bash launcher; local use)"

# 使用 aria2c 下载单个文件；aria2c 不存在或下载失败时返回 1。
_aria2c_fetch() {
    local url=$1 dest=$2 connect_timeout=${3:-20} max_tries=${4:-3}
    local dir base logfile rc msg

    have aria2c || return 1
    [[ $connect_timeout =~ ^[0-9]+$ ]] || connect_timeout=20
    [[ $max_tries =~ ^[0-9]+$ ]] || max_tries=3
    dir=$(dirname -- "$dest")
    base=$(basename -- "$dest")
    mkdir -p -- "$dir" || return 1
    mkdir -p -- "$CACHE_DIR" 2>/dev/null || true
    logfile="$CACHE_DIR/.aria2c.$$.$RANDOM.log"

    aria2c --quiet=true --no-conf=true \
        --allow-overwrite=true --auto-file-renaming=false --continue=false \
        --file-allocation=none \
        --dir="$dir" --out="$base" \
        --user-agent="$USER_AGENT" \
        --connect-timeout="$connect_timeout" --timeout=60 \
        --max-tries="$max_tries" --retry-wait=1 \
        --max-connection-per-server=4 --split=4 --min-split-size=8M \
        --console-log-level=error --summary-interval=0 \
        "$url" >"$logfile" 2>&1
    rc=$?
    rm -f -- "${dest}.aria2"
    if (( rc != 0 )); then
        msg=$(head -n 2 "$logfile" 2>/dev/null | tr '\n' ' ')
        log "aria2c 下载失败${msg:+: $msg}"
    fi
    rm -f -- "$logfile"
    return $rc
}

http_fetch() {
    local url=$1 dest=$2
    local -a curl_args wget_args
    mkdir -p "$(dirname "$dest")" || return 1

    if have aria2c && _aria2c_fetch "$url" "$dest"; then
        return 0
    fi
    if have curl; then
        curl_args=(-fsSL --retry 2 --retry-delay 1 --connect-timeout 20 --max-time 1800
                   -A "$USER_AGENT" -o "$dest" "$url")
        curl "${curl_args[@]}" >/dev/null 2>&1
        return $?
    fi
    if have wget; then
        wget_args=(-q -O "$dest" --tries=3 --timeout=60 --user-agent="$USER_AGENT" "$url")
        wget "${wget_args[@]}" >/dev/null 2>&1
        return $?
    fi
    log "缺少下载工具: 需要 aria2c、curl 或 wget"
    return 1
}

http_get_string() {
    local url=$1 tmp rc
    tmp="$CACHE_DIR/.http-get.$$.$RANDOM"
    mkdir -p -- "$CACHE_DIR" 2>/dev/null || true
    if http_fetch "$url" "$tmp"; then
        cat -- "$tmp"
        rc=0
    else
        rc=1
    fi
    rm -f -- "$tmp"
    return $rc
}

# 微软登录等 JSON/表单请求需要 curl；这里不自动重试，由调用方处理 OAuth 错误。
# 输出 HTTP 状态码，响应体写入 outfile；curl 本身失败时返回非 0。
http_post_form() {
    local url=$1 out=$2
    shift 2
    local key value body="" tmp rc
    local -a pairs=()

    have curl || {
        log "该请求需要 curl"
        return 1
    }
    while (( $# >= 2 )); do
        key=$1
        value=$2
        shift 2
        pairs+=("$(urlencode "$key")=$(urlencode "$value")")
    done
    if (( ${#pairs[@]} > 0 )); then
        local IFS='&'
        body="${pairs[*]}"
    fi
    tmp="$CACHE_DIR/.post-form.$$.$RANDOM"
    mkdir -p "$CACHE_DIR" 2>/dev/null || true
    ( umask 077; printf '%s' "$body" >"$tmp" ) || return 1
    curl -sS -L --connect-timeout 20 --max-time 90 -A "$USER_AGENT" \
        -H 'Content-Type: application/x-www-form-urlencoded' \
        -H 'Accept: application/json' \
        --data-binary "@$tmp" -o "$out" -w '%{http_code}' "$url" 2>/dev/null
    rc=$?
    rm -f -- "$tmp"
    return $rc
}

http_post_json() {
    local url=$1 data_file=$2 out=$3
    have curl || {
        log "该请求需要 curl"
        return 1
    }
    curl -sS -L --connect-timeout 20 --max-time 90 -A "$USER_AGENT" \
        -H 'Content-Type: application/json' -H 'Accept: application/json' \
        --data-binary "@$data_file" -o "$out" -w '%{http_code}' "$url" 2>/dev/null
}

http_get_auth_json() {
    local url=$1 token=$2 out=$3
    have curl || {
        log "该请求需要 curl"
        return 1
    }
    curl -sS -L --connect-timeout 20 --max-time 90 -A "$USER_AGENT" \
        -H 'Accept: application/json' -H "Authorization: Bearer $token" \
        -o "$out" -w '%{http_code}' "$url" 2>/dev/null
}

download_verified() {
    local url=$1 dest=$2 sha1=${3:-} label=${4:-$2}
    local attempt tmp

    mkdir -p "$(dirname "$dest")" || return 1
    for attempt in 1 2 3; do
        if [[ -f $dest ]]; then
            if [[ -z $sha1 ]] || verify_sha1 "$dest" "$sha1"; then
                return 0
            fi
            log "现有文件校验失败，重新下载: $label"
            rm -f -- "$dest"
        fi
        tmp="${dest}.part.$$.$RANDOM"
        if http_fetch "$url" "$tmp"; then
            if [[ -n $sha1 ]] && ! verify_sha1 "$tmp" "$sha1"; then
                log "SHA1 不匹配: $label (期望 $sha1)"
                rm -f -- "$tmp"
            else
                mv -f -- "$tmp" "$dest" && return 0
                rm -f -- "$tmp"
            fi
        else
            log "下载失败（第 $attempt 次）: $label <- $url"
            rm -f -- "$tmp"
        fi
        if (( attempt < 3 )); then
            sleep "$attempt"
        fi
    done
    log "放弃下载: $label"
    return 1
}

# download_pool <清单文件> <并发数> <起始百分比> <跨度> <显示名称>
# 清单每行: url<TAB>目标路径<TAB>sha1(可空)<TAB>显示名
# stdout 只输出 progress 协议，供 run_task 使用。
download_pool() {
    local list=$1 threads=${2:-4} start=${3:-0} span=${4:-100} label=${5:-下载}
    local url dest sha1 item total done=0 failed=0 running=0 pct last_pct=-1

    [[ -f $list ]] || {
        progress $((start + span)) "$label: 没有待下载内容"
        return 0
    }
    total=$(wc -l <"$list" 2>/dev/null | tr -d ' ')
    [[ $total =~ ^[0-9]+$ ]] || total=0
    if (( total == 0 )); then
        progress $((start + span)) "$label: 全部文件已存在"
        return 0
    fi
    [[ $threads =~ ^[0-9]+$ ]] || threads=4
    (( threads < 1 )) && threads=1
    (( threads > 16 )) && threads=16

    while IFS=$'\t' read -r url dest sha1 item || [[ -n ${url:-} ]]; do
        [[ -n ${url:-} && -n ${dest:-} ]] || continue
        # 清单用 "-" 表示“没有 sha1”，避免空字段被 read 的空白分隔规则吞掉。
        [[ $sha1 == "-" ]] && sha1=""
        (
            download_verified "$url" "$dest" "$sha1" "$item"
        ) </dev/null >>"$CURRENT_LOG" 2>&1 &
        (( running++ ))
        while (( running >= threads )); do
            if wait -n; then
                :
            else
                (( failed++ ))
            fi
            (( running-- ))
            (( done++ ))
            pct=$(( start + done * span / total ))
            if (( pct != last_pct )); then
                progress "$pct" "$label ($done/$total)"
                last_pct=$pct
            fi
        done
    done <"$list"

    while (( running > 0 )); do
        if wait -n; then
            :
        else
            (( failed++ ))
        fi
        (( running-- ))
        (( done++ ))
        pct=$(( start + done * span / total ))
        if (( pct != last_pct )); then
            progress "$pct" "$label ($done/$total)"
            last_pct=$pct
        fi
    done

    if (( failed > 0 )); then
        progress $((start + span)) "$label: $failed/$total 个文件下载失败"
        log "$label: $failed/$total 个文件下载失败"
        return 1
    fi
    progress $((start + span)) "$label: 完成 ($total 个文件)"
    return 0
}

# ---------------------------------------------------------------------------
# JSON 读取（由 lib/json.awk 提供解析）
# ---------------------------------------------------------------------------

declare -gA JT=() JV=() JL=()
JSON_FILE=""

# 把 JSON 文件解析并加载到 JV/JT/JL。
# 注意：全局只有一个当前 JSON，下一次 json_load 会覆盖上一个。
json_load() {
    local file=$1 flat err
    [[ -f $file ]] || {
        log "JSON 文件不存在: $file"
        return 1
    }

    flat="$CACHE_DIR/.json-flat.$$.$RANDOM"
    err="${flat}.err"
    mkdir -p "$CACHE_DIR" 2>/dev/null || true
    if ! LC_ALL=C awk -f "$MODULE_DIR/json.awk" "$file" >"$flat" 2>"$err"; then
        log "JSON 解析失败: $file: $(tr '\n' ' ' <"$err" 2>/dev/null)"
        rm -f -- "$flat" "$err"
        return 1
    fi
    rm -f -- "$err"

    JT=()
    JV=()
    JL=()
    local path type value
    while IFS=$'\t' read -r path type value; do
        # 根节点（路径为空）也可能是数组，例如 Modrinth 的版本列表接口。
        [[ -n ${type:-} ]] || continue
        JT["$path"]=$type
        if [[ $type == a ]]; then
            JL["$path"]=$value
        else
            JV["$path"]=$value
        fi
    done <"$flat"
    rm -f -- "$flat"
    JSON_FILE="$file"
    return 0
}

json_has() {
    local p=$1
    [[ -n ${JT[$p]+x} ]]
}

json_type() {
    local p=$1
    printf '%s' "${JT[$p]:-}"
}

# 读取标量；对象/数组不存在或类型不符时返回 1
json_get() {
    local p=$1
    if [[ -n ${JT[$p]+x} && ${JT[$p]} != o && ${JT[$p]} != a ]]; then
        printf '%s' "${JV[$p]}"
        return 0
    fi
    return 1
}

json_get_or() {
    local p=$1 default=${2:-}
    if json_get "$p"; then
        return 0
    fi
    printf '%s' "$default"
}

json_is_array() {
    [[ ${JT[$1]:-} == a ]]
}

json_len() {
    local p=$1
    if [[ ${JT[$p]:-} == a ]]; then
        printf '%s' "${JL[$p]}"
        return 0
    fi
    return 1
}

# 列出对象的直接子节点: "<转义后的键>\t<类型>"
json_children() {
    local prefix=${1%/} k rest
    for k in "${!JT[@]}"; do
        [[ $k == "$prefix"/* ]] || continue
        rest=${k#"$prefix"/}
        [[ $rest == */* ]] && continue
        printf '%s\t%s\n' "$rest" "${JT[$k]}"
    done
}

# 检查 JSON 中是否存在某个路径（含容器）
json_exists() {
    json_has "$1"
}
