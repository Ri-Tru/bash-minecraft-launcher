#!/usr/bin/env bash
# loaders.sh - Forge / NeoForge 版本探测与客户端安装。
#
# Forge 使用官方 promotions_slim.json 和 installer：
#   https://maven.minecraftforge.net/net/minecraftforge/forge/<mc>-<ver>/forge-<mc>-<ver>-installer.jar
# NeoForge 使用 Maven metadata 和 installer：
#   https://maven.neoforged.net/releases/net/neoforged/neoforge/<ver>/neoforge-<ver>-installer.jar
# 官方 NeoForge Maven 不可用时回退到 neoforged.forgecdn.net，并把安装器内两个 JSON
# 中的 maven.neoforged.net 替换为镜像域名后重试。

FORGE_PROMOTIONS_URL="https://files.minecraftforge.net/net/minecraftforge/forge/promotions_slim.json"
FORGE_MAVEN_BASE="https://maven.minecraftforge.net/net/minecraftforge/forge"
NEOFORGE_MAVEN_BASE="https://maven.neoforged.net/releases/net/neoforged/neoforge"
NEOFORGE_MIRROR_BASE="https://neoforged.forgecdn.net/releases/net/neoforged/neoforge"
NEOFORGE_MIRROR_LABEL="https://neoforged.forgecdn.net/releases/"

NF_INSTALLER_SOURCE=""
VER_JAVA_BIN=""

# ---------------------------------------------------------------------------
# 版本探测
# ---------------------------------------------------------------------------

forge_fetch_promotions() {
    local force=${1:-0} cache="$CACHE_DIR/forge-promotions.json" now mtime tmp
    mkdir -p "$CACHE_DIR" || return 1
    if [[ -s $cache && $force != 1 ]]; then
        mtime=$(stat -c %Y "$cache" 2>/dev/null || echo 0)
        now=$(date +%s)
        if [[ $mtime =~ ^[0-9]+$ ]] && (( now - mtime < 3600 )); then
            return 0
        fi
    fi
    tmp="${cache}.part.$$"
    if http_fetch "$FORGE_PROMOTIONS_URL" "$tmp"; then
        mv -f -- "$tmp" "$cache"
        return 0
    fi
    rm -f -- "$tmp"
    if [[ -s $cache ]]; then
        log "无法刷新 Forge 版本列表，使用本地缓存"
        return 0
    fi
    log "无法获取 Forge 版本列表"
    return 1
}

# 输出适用于指定 Minecraft 版本的 Forge 版本（优先 recommended）。
forge_choose_version() {
    local mc=${1:-} cache="$CACHE_DIR/forge-promotions.json" v=""
    valid_version_id "$mc" || return 1
    forge_fetch_promotions || return 1
    json_load "$cache" || return 1
    v=$(json_get "/promos/$mc-recommended" || true)
    [[ -n $v ]] || v=$(json_get "/promos/$mc-latest" || true)
    [[ -n $v ]] || return 1
    printf '%s' "$v"
}

# Minecraft 版本 -> NeoForge 版本前缀。
# 1.21.4 -> 21.4.；1.21 -> 21.0.；26.4.1 -> 26.4.1.；26.4 -> 26.4.0.
neoforge_version_prefix() {
    local mc=${1:-} a b c
    if [[ $mc =~ ^1\.([0-9]+)(\.([0-9]+))?$ ]]; then
        a=${BASH_REMATCH[1]}
        c=${BASH_REMATCH[3]:-0}
        printf '%s.%s.' "$a" "$c"
        return 0
    fi
    if [[ $mc =~ ^([0-9]+)\.([0-9]+)(\.([0-9]+))?$ ]]; then
        a=${BASH_REMATCH[1]}
        b=${BASH_REMATCH[2]}
        c=${BASH_REMATCH[4]:-0}
        printf '%s.%s.%s.' "$a" "$b" "$c"
        return 0
    fi
    return 1
}

# 依次尝试官方源和镜像下载（短连接超时，避免官方源不可用时等待过久）。
_nf_get() {
    local dest=$1 connect_timeout=$2 max_time=$3 url=$4
    if have aria2c; then
        if _aria2c_fetch "$url" "$dest" "$connect_timeout" 1; then
            return 0
        fi
    fi
    if have curl; then
        curl -fsSL --connect-timeout "$connect_timeout" --max-time "$max_time" \
            -A "$USER_AGENT" -o "$dest" "$url" 2>/dev/null
        return $?
    fi
    http_fetch "$url" "$dest"
}

neoforge_fetch_metadata() {
    local force=${1:-0} cache="$CACHE_DIR/neoforge-maven-metadata.xml"
    local now mtime tmp url official mirror
    mkdir -p "$CACHE_DIR" || return 1
    if [[ -s $cache && $force != 1 ]]; then
        mtime=$(stat -c %Y "$cache" 2>/dev/null || echo 0)
        now=$(date +%s)
        if [[ $mtime =~ ^[0-9]+$ ]] && (( now - mtime < 3600 )); then
            return 0
        fi
    fi
    official="${NEOFORGE_MAVEN_BASE%/neoforge}/neoforge/maven-metadata.xml"
    mirror="${NEOFORGE_MIRROR_BASE%/neoforge}/neoforge/maven-metadata.xml"
    tmp="${cache}.part.$$"
    for url in "$official" "$mirror"; do
        if _nf_get "$tmp" 6 120 "$url"; then
            mv -f -- "$tmp" "$cache"
            return 0
        fi
        rm -f -- "$tmp"
    done
    if [[ -s $cache ]]; then
        log "无法刷新 NeoForge 版本列表，使用本地缓存"
        return 0
    fi
    log "无法获取 NeoForge 版本列表"
    return 1
}

# 列出 Maven metadata 中的 NeoForge 版本（每行一个）。
neoforge_list_versions() {
    local cache="$CACHE_DIR/neoforge-maven-metadata.xml"
    [[ -s $cache ]] || return 1
    grep -o '<version>[^<]*</version>' "$cache" 2>/dev/null |
        sed -e 's#<version>##' -e 's#</version>##'
}

# 为指定 Minecraft 版本选择 NeoForge：优先最新稳定版，没有稳定版时选最新 beta。
neoforge_choose_version() {
    local mc=${1:-} prefix v stable="" beta=""
    valid_version_id "$mc" || return 1
    prefix=$(neoforge_version_prefix "$mc") || return 1
    neoforge_fetch_metadata || return 1
    while IFS= read -r v; do
        [[ -n $v && $v == "$prefix"* ]] || continue
        [[ $v == *+snapshot* || $v == *-alpha* ]] && continue
        if [[ $v == *-beta* ]]; then
            beta=$v
        else
            stable=$v
        fi
    done < <(neoforge_list_versions)
    if [[ -n $stable ]]; then
        printf '%s' "$stable"
        return 0
    fi
    if [[ -n $beta ]]; then
        printf '%s' "$beta"
        return 0
    fi
    return 1
}

forge_version_id() {
    printf '%s-forge-%s' "$1" "$2"
}

neoforge_version_id() {
    printf 'neoforge-%s' "$1"
}

forge_installer_url() {
    local mc=$1 fver=$2
    printf '%s/%s-%s/forge-%s-%s-installer.jar' "$FORGE_MAVEN_BASE" "$mc" "$fver" "$mc" "$fver"
}

neoforge_installer_url() {
    local nver=$1
    printf '%s/%s/neoforge-%s-installer.jar' "$NEOFORGE_MAVEN_BASE" "$nver" "$nver"
}

neoforge_installer_mirror_url() {
    local nver=$1
    printf '%s/%s/neoforge-%s-installer.jar' "$NEOFORGE_MIRROR_BASE" "$nver" "$nver"
}

# ---------------------------------------------------------------------------
# 安装辅助
# ---------------------------------------------------------------------------

# 解析启动器配置中的 Java，并检查是否满足基础版本的 Java 要求。
# 结果留在 VER_JAVA_BIN 中。
resolve_installer_java() {
    local mc=$1 file req="" major
    resolve_java_bin || {
        log "找不到 Java: ${CFG_JAVA:-java}。请在设置中填写可用的 Java 路径。"
        return 1
    }
    file="$VERSIONS_DIR/$mc/$mc.json"
    if [[ -f $file ]] && json_load "$file"; then
        req=$(json_get /javaVersion/majorVersion || true)
    fi
    [[ $req =~ ^[0-9]+$ ]] || req=8
    major=$(java_major_of "$VER_JAVA_BIN") || {
        log "无法识别 Java 版本: $VER_JAVA_BIN"
        return 1
    }
    log "安装器 Java: $VER_JAVA_BIN (major $major)，基础版本要求 >= $req"
    if (( major < req )); then
        log "当前 Java 版本过低：安装该版本至少需要 Java $req，检测到 Java $major。"
        return 1
    fi
    return 0
}

ensure_launcher_profiles() {
    local base=$1 file="$GAME_DIR/launcher_profiles.json"
    [[ -f $file ]] && return 0
    {
        printf '{\n'
        printf '  "profiles": {\n'
        printf '    "bash-minecraft-launcher": {\n'
        printf '      "name": "Bash Minecraft Launcher",\n'
        printf '      "type": "custom",\n'
        printf '      "lastVersionId": "%s"\n' "$base"
        printf '    }\n'
        printf '  },\n'
        printf '  "selectedProfile": "bash-minecraft-launcher",\n'
        printf '  "version": 3\n'
        printf '}\n'
    } >"$file" || {
        log "无法创建 launcher_profiles.json"
        return 1
    }
    log "已创建供 Forge/NeoForge 安装器使用的 launcher_profiles.json"
    return 0
}

# 将 NeoForge 安装器 JSON 中的官方 Maven 域名替换为镜像域名。
_neoforge_patch_installer() {
    local src=$1 dest=$2 workdir
    workdir="$CACHE_DIR/.neoforge-patch.$$.$RANDOM"
    mkdir -p "$workdir" || return 1
    if ! have unzip || ! have jar; then
        log "无法修改 NeoForge 安装器：回退镜像需要 unzip 与 jar"
        rm -rf -- "$workdir"
        return 1
    fi
    if ! unzip -p "$src" install_profile.json 2>/dev/null |
        sed 's/maven\.neoforged\.net/neoforged.forgecdn.net/g' >"$workdir/install_profile.json"; then
        log "无法读取 NeoForge 安装器的 install_profile.json"
        rm -rf -- "$workdir"
        return 1
    fi
    if ! unzip -p "$src" version.json 2>/dev/null |
        sed 's/maven\.neoforged\.net/neoforged.forgecdn.net/g' >"$workdir/version.json"; then
        log "无法读取 NeoForge 安装器的 version.json"
        rm -rf -- "$workdir"
        return 1
    fi
    cp -f -- "$src" "$dest" || {
        rm -rf -- "$workdir"
        return 1
    }
    if ! ( cd "$workdir" && jar uf "$dest" install_profile.json version.json ) >>"$CURRENT_LOG" 2>&1; then
        log "无法写回改过的 NeoForge 安装器"
        rm -rf -- "$workdir"
        rm -f -- "$dest"
        return 1
    fi
    rm -rf -- "$workdir"
    return 0
}

_neoforge_run_installer() {
    local installer=$1
    (
        cd -- "$GAME_DIR" || exit 1
        "$VER_JAVA_BIN" -Djava.awt.headless=true -jar "$installer" \
            --installClient "$GAME_DIR" --mirror "$NEOFORGE_MIRROR_LABEL"
    ) >>"$CURRENT_LOG" 2>&1
}

_neoforge_download_installer() {
    local nver=$1 dest=$2 official mirror tmp
    official=$(neoforge_installer_url "$nver")
    mirror=$(neoforge_installer_mirror_url "$nver")
    mkdir -p "$(dirname "$dest")" || return 1
    tmp="${dest}.part.$$"
    if _nf_get "$tmp" 8 300 "$official"; then
        mv -f -- "$tmp" "$dest"
        NF_INSTALLER_SOURCE="official"
        return 0
    fi
    rm -f -- "$tmp"
    if _nf_get "$tmp" 8 300 "$mirror"; then
        mv -f -- "$tmp" "$dest"
        NF_INSTALLER_SOURCE="mirror"
        return 0
    fi
    rm -f -- "$tmp"
    return 1
}

# ---------------------------------------------------------------------------
# 任务函数（供 run_task 调用）
# ---------------------------------------------------------------------------

# task_install_forge <Minecraft版本> [Forge版本]
task_install_forge() {
    local mc=$1 fver=${2:-} id installer url
    local base_file="$VERSIONS_DIR/$mc/$mc.json"

    valid_version_id "$mc" || {
        log "非法 Minecraft 版本号: $mc"
        return 1
    }
    if [[ -z $fver ]]; then
        progress 3 "获取 Forge 版本列表..."
        fver=$(forge_choose_version "$mc") || {
            log "Minecraft $mc 没有可用的 Forge 版本"
            return 1
        }
    fi
    valid_version_id "$fver" || {
        log "非法 Forge 版本号: $fver"
        return 1
    }
    if [[ ! -f $base_file ]]; then
        log "尚未安装原版 Minecraft $mc，请先下载该版本"
        return 1
    fi
    resolve_installer_java "$mc" || return 1

    id=$(forge_version_id "$mc" "$fver")
    valid_version_id "$id" || {
        log "生成的 Forge 版本 ID 非法: $id"
        return 1
    }
    installer="$CACHE_DIR/forge-$mc-$fver-installer.jar"
    url=$(forge_installer_url "$mc" "$fver")

    progress 10 "下载 Forge 安装器 $fver ..."
    if ! download_verified "$url" "$installer" "" "Forge 安装器 $fver"; then
        return 1
    fi
    ensure_launcher_profiles "$mc" || return 1

    progress 35 "运行 Forge 安装器（无界面，可能需要几分钟）..."
    log "运行 Forge 安装器: $installer (Minecraft $mc, Forge $fver)"
    if ! (
        cd -- "$GAME_DIR" || exit 1
        "$VER_JAVA_BIN" -Djava.awt.headless=true -jar "$installer" --installClient "$GAME_DIR"
    ) >>"$CURRENT_LOG" 2>&1; then
        log "Forge 安装器执行失败"
        return 1
    fi
    if [[ ! -f "$VERSIONS_DIR/$id/$id.json" ]]; then
        log "Forge 安装器没有生成预期版本: versions/$id/$id.json"
        return 1
    fi
    : >"$VERSIONS_DIR/$id/.complete" 2>/dev/null || true
    rm -f -- "$installer"
    progress 100 "Forge $fver 安装完成（$id）"
    return 0
}

# task_install_neoforge <Minecraft版本> [NeoForge版本]
task_install_neoforge() {
    local mc=$1 nver=${2:-} id installer patched
    local base_file="$VERSIONS_DIR/$mc/$mc.json"
    local need_patch=0 run1_ok=0

    valid_version_id "$mc" || {
        log "非法 Minecraft 版本号: $mc"
        return 1
    }
    if [[ -z $nver ]]; then
        progress 3 "获取 NeoForge 版本列表..."
        nver=$(neoforge_choose_version "$mc") || {
            log "Minecraft $mc 没有可用的 NeoForge 版本"
            return 1
        }
    fi
    valid_version_id "$nver" || {
        log "非法 NeoForge 版本号: $nver"
        return 1
    }
    if [[ ! -f $base_file ]]; then
        log "尚未安装原版 Minecraft $mc，请先下载该版本"
        return 1
    fi
    resolve_installer_java "$mc" || return 1

    id=$(neoforge_version_id "$nver")
    valid_version_id "$id" || {
        log "生成的 NeoForge 版本 ID 非法: $id"
        return 1
    }
    installer="$CACHE_DIR/neoforge-$nver-installer.jar"

    progress 8 "下载 NeoForge 安装器 $nver ..."
    if ! _neoforge_download_installer "$nver" "$installer"; then
        return 1
    fi
    if [[ $NF_INSTALLER_SOURCE == mirror ]]; then
        need_patch=1
        log "官方 NeoForge Maven 不可用，已从镜像获取安装器"
    fi
    ensure_launcher_profiles "$mc" || return 1

    progress 30 "运行 NeoForge 安装器（无界面，可能需要几分钟）..."
    log "运行 NeoForge 安装器: $installer (Minecraft $mc, NeoForge $nver, 来源 $NF_INSTALLER_SOURCE)"
    if (( need_patch == 0 )); then
        if _neoforge_run_installer "$installer"; then
            run1_ok=1
        else
            log "NeoForge 安装器首次执行失败，尝试镜像源重试"
        fi
    fi

    if (( run1_ok == 0 )); then
        patched="${installer%.jar}-mirror.jar"
        if ! _neoforge_patch_installer "$installer" "$patched"; then
            return 1
        fi
        progress 45 "使用镜像源重试 NeoForge 安装器..."
        if ! _neoforge_run_installer "$patched"; then
            log "NeoForge 安装器执行失败"
            return 1
        fi
    fi

    if [[ ! -f "$VERSIONS_DIR/$id/$id.json" ]]; then
        log "NeoForge 安装器没有生成预期版本: versions/$id/$id.json"
        return 1
    fi
    : >"$VERSIONS_DIR/$id/.complete" 2>/dev/null || true
    rm -f -- "$installer" "${installer%.jar}-mirror.jar"
    progress 100 "NeoForge $nver 安装完成（$id）"
    return 0
}
