#!/usr/bin/env bash
# 离线单元测试：不访问网络。用法: tests/run.sh
set -u
set -o pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
TEST_HOME="$ROOT/.tmp/tests"
rm -rf -- "$TEST_HOME"
mkdir -p "$TEST_HOME/config" "$TEST_HOME/data"
export MC_LAUNCHER_HOME="$TEST_HOME/data"
export MC_LAUNCHER_CONFIG="$TEST_HOME/config/config"

# 直接加载模块（不执行 main），以便测试内部函数
MODULE_DIR="$ROOT/lib"
DATA_ROOT="$MC_LAUNCHER_HOME"
CONFIG_FILE="$MC_LAUNCHER_CONFIG"
source "$MODULE_DIR/common.sh"
source "$MODULE_DIR/ms.sh"
source "$MODULE_DIR/game.sh"
source "$MODULE_DIR/loaders.sh"
source "$MODULE_DIR/fabric.sh"
source "$MODULE_DIR/mods.sh"
source "$MODULE_DIR/gui.sh"
source "$MODULE_DIR/ui.sh"

pass=0
fail=0
ok() { pass=$((pass + 1)); printf '  ok   %s\n' "$1"; }
bad() { fail=$((fail + 1)); printf '  FAIL %s\n' "$1" >&2; }
check_eq() { # 名称 实际 期望
    if [[ $2 == "$3" ]]; then ok "$1"; else bad "$1 (实际: [$2], 期望: [$3])"; fi
}
check_contains() { # 名称 文本 子串
    if [[ $2 == *"$3"* ]]; then ok "$1"; else bad "$1 (缺少 [$3])"; fi
}

detect_platform
load_config
ensure_dirs
MAIN_LOG="$LOG_DIR/launcher.log"
CURRENT_LOG="$MAIN_LOG"
: >"$MAIN_LOG"

echo "[1] JSON 解析"
json_load "$ROOT/tests/fixtures/json.json"
check_eq "根对象类型" "$(json_type '#')" "o"
check_eq "Unicode 转义" "$(json_get /text)" "中文 中文 😀"
check_eq "字符串转义" "$(json_get /escaped)" 'a b c"d\e/f'
check_eq "布尔 true" "$(json_get /bool)" "1"
check_eq "布尔 false" "$(json_get /no)" "0"
check_eq "null" "$(json_type /nil)" "z"
check_eq "数字" "$(json_get /num)" "-1.5e2"
check_eq "空数组长度" "$(json_len /empty)" "0"
check_eq "数组字符串" "$(json_get /list/1)" "two"
check_eq "JSON Pointer 转义后的键" "$(json_get '/list/2/key~1with~0chars')" "value"
check_eq "含斜杠的键" "$(json_get '/slash~1key')" "x"
check_eq "转义键还原" "$(json_unescape_pointer 'key~1with~0chars')" "key/with~chars"
printf '[1,2,3]' >"$TEST_HOME/root-array.json"
json_load "$TEST_HOME/root-array.json"
check_eq "根数组长度" "$(json_len '#')" "3"
check_eq "根数组元素" "$(json_get /1)" "2"

echo "[2] 基础工具"
check_eq "URL 编码" "$(urlencode 'a b+c/中')" "a%20b%2Bc%2F%E4%B8%AD"
check_eq "maven 坐标" "$(maven_to_relpath 'com.example:lib:1.2.3')" "com/example/lib/1.2.3/lib-1.2.3.jar"
check_eq "maven classifier" "$(maven_to_relpath 'com.example:lib:1.2.3:natives-linux@zip')" "com/example/lib/1.2.3/lib-1.2.3-natives-linux.zip"
check_eq "离线 UUID（Java nameUUIDFromBytes 兼容）" "$(offline_uuid Steve)" "5627dd98-e6be-3c21-b8a8-e92344183641"
if safe_relative_path 'a/../b'; then bad "路径穿越应被拒绝"; else ok "路径穿越被拒绝"; fi
if safe_relative_path '/abs/path'; then bad "绝对路径应被拒绝"; else ok "绝对路径被拒绝"; fi
if safe_relative_path 'a/b-c.jar'; then ok "普通相对路径允许"; else bad "普通相对路径被错误拒绝"; fi
valid_username 'Steve_123' && ok "用户名校验通过" || bad "有效用户名被拒绝"
valid_username 'bad name' && bad "非法用户名被接受" || ok "非法用户名被拒绝"
valid_version_id 'fabric-loader-0.20.1-26.4.1' && ok "版本号校验通过" || bad "有效版本号被拒绝"
valid_version_id '../evil' && bad "路径型版本号被接受" || ok "路径型版本号被拒绝"
_queue_if_needed "https://example.invalid/f.jar" "$TEST_HOME/missing/lib.jar" "" "空哈希库" "$TEST_HOME/queue-test.tsv"
queued=$(cat "$TEST_HOME/queue-test.tsv")
check_eq "空 SHA1 在下载清单中以占位符保存" "$queued" $'https://example.invalid/f.jar\t'"$TEST_HOME/missing/lib.jar"$'\t-\t空哈希库'
queue_parts=()
IFS=$'\t' read -r -a queue_parts <<<"$queued"
check_eq "下载清单字段数（空 SHA1 不吞列）" "${#queue_parts[@]}" "4"

echo "[3] 规则与版本继承"
mkdir -p "$VERSIONS_DIR/1.0-test" "$VERSIONS_DIR/fabric-loader-0.1-1.0-test"
cp "$ROOT/tests/fixtures/version.json" "$VERSIONS_DIR/1.0-test/1.0-test.json"
cp "$ROOT/tests/fixtures/fabric-profile.json" "$VERSIONS_DIR/fabric-loader-0.1-1.0-test/fabric-loader-0.1-1.0-test.json"
if prepare_version_metadata 'fabric-loader-0.1-1.0-test'; then ok "继承版本元数据准备"; else bad "继承版本元数据准备"; fi
check_eq "子版本 mainClass 覆盖父版本" "$VER_MAIN_CLASS" "example.FabricMain"
check_eq "Java 版本继承" "$VER_JAVA_MAJOR" "17"
check_eq "资源索引继承" "$VER_ASSET_INDEX_ID" "test-assets"
check_eq "客户端下载继承" "$VER_CLIENT_URL" "https://example.invalid/client.jar"
check_eq "继承链顺序" "${VERSION_CHAIN[*]}" "1.0-test fabric-loader-0.1-1.0-test"
check_eq "R 依赖库 classpath 数量" "${#VER_CP_LIBS[@]}" "4"
check_eq "原生库数量" "${#VER_NATIVE_JARS[@]}" "2"
check_eq "原生库 1" "${VER_NATIVE_JARS[0]}" "$MC_LIB_DIR/com/example/native/1.0/native-1.0-natives-linux.jar"
check_eq "原生库 2" "${VER_NATIVE_JARS[1]}" "$MC_LIB_DIR/com/example/nativeonly/1.0/nativeonly-1.0-natives-linux.jar"
check_eq "Fabric 依赖库路径" "${VER_CP_LIBS[3]}" "$MC_LIB_DIR/net/fabricmc/fabric-loader/0.1/fabric-loader-0.1.jar"
check_eq "Fabric 库下载 URL" "${DL_URL[${#DL_URL[@]}-2]}" "https://maven.fabricmc.net/net/fabricmc/fabric-loader/0.1/fabric-loader-0.1.jar"
check_eq "linux 游戏参数数量" "${#VER_GAME_ARGS[@]}" "7"
check_eq "游戏参数 1" "${VER_GAME_ARGS[0]}" "--username"
check_eq "跳过 demo 参数" "${VER_GAME_ARGS[4]}" "--linux"
check_eq "子版本追加参数" "${VER_GAME_ARGS[6]}" "--fabric"
check_eq "JVM 参数合并数量" "${#VER_JVM_ARGS[@]}" "4"
check_eq "OSX 规则被过滤（无 --mac）" "$(printf '%s\n' "${VER_GAME_ARGS[@]}" | grep -c -- '--mac' || true)" "0"
check_eq "OSX 库被过滤" "$(printf '%s\n' "${VER_CP_LIBS[@]}" | grep -c 'osx-only' || true)" "0"
check_eq "client 下载条目存在" "$(printf '%s\n' "${DL_PATH[@]}" | grep -c '1.0-test.jar' || true)" "1"

echo "[4] 启动命令生成"
CFG_USERNAME="Steve"
CFG_MEMORY=2048
resolve_java_bin && ok "找到 Java" || bad "未找到 Java"
VER_JAVA_BIN=${VER_JAVA_BIN:-/usr/bin/java}
LAUNCH_UUID=$(offline_uuid "$CFG_USERNAME")
if build_launch_command; then ok "构建启动命令"; else bad "构建启动命令"; fi
joined=" ${LAUNCH_ARGS[*]} "
check_contains "主类进入命令" "$joined" " example.FabricMain "
check_contains "内存参数 -Xmx2048M" "$joined" " -Xmx2048M "
check_contains "用户名替换" "$joined" " --username Steve "
check_contains "UUID 替换" "$joined" " --uuid 5627dd98-e6be-3c21-b8a8-e92344183641 "
check_contains "子版本 JVM 参数" "$joined" " -DFabric=1 "
if [[ $joined == *'${'* ]]; then bad "命令中残留未替换占位符"; else ok "占位符全部替换"; fi
check_eq "natives 占位符" "${LAUNCH_ARGS[3]}" "-Djava.library.path=$VER_NATIVES_DIR"

echo "[5] Forge / NeoForge 版本选择"
cp "$ROOT/tests/fixtures/forge-promotions.json" "$CACHE_DIR/forge-promotions.json"
touch "$CACHE_DIR/forge-promotions.json"
cp "$ROOT/tests/fixtures/neoforge-maven-metadata.xml" "$CACHE_DIR/neoforge-maven-metadata.xml"
touch "$CACHE_DIR/neoforge-maven-metadata.xml"
check_eq "Forge preferred recommended" "$(forge_choose_version 1.21.4)" "54.1.22"
check_eq "Forge fallback latest" "$(forge_choose_version 1.21.5)" "55.1.18"
check_eq "Forge 26.4.1" "$(forge_choose_version 26.4.1)" "68.0.1"
check_eq "Forge 无支持版本" "$(forge_choose_version 1.12.2 || true)" ""
check_eq "NeoForge 前缀 1.21.4" "$(neoforge_version_prefix 1.21.4)" "21.4."
check_eq "NeoForge 前缀 1.21" "$(neoforge_version_prefix 1.21)" "21.0."
check_eq "NeoForge 前缀 26.4" "$(neoforge_version_prefix 26.4)" "26.4.0."
check_eq "NeoForge 前缀 26.4.1" "$(neoforge_version_prefix 26.4.1)" "26.4.1."
check_eq "NeoForge 稳定版优先" "$(neoforge_choose_version 1.21.4)" "21.4.161"
check_eq "NeoForge beta 回退" "$(neoforge_choose_version 26.4.1)" "26.4.1.3-beta"
check_eq "NeoForge 快照无版本" "$(neoforge_choose_version 26.4.1-rc-1 || true)" ""
check_eq "Forge 版本 ID" "$(forge_version_id 26.4.1 68.0.1)" "26.4.1-forge-68.0.1"
check_eq "NeoForge 版本 ID" "$(neoforge_version_id 26.4.1.3-beta)" "neoforge-26.4.1.3-beta"
check_eq "Forge 安装器 URL" "$(forge_installer_url 26.4.1 68.0.1)" \
    "https://maven.minecraftforge.net/net/minecraftforge/forge/26.4.1-68.0.1/forge-26.4.1-68.0.1-installer.jar"
check_eq "NeoForge 镜像安装器 URL" "$(neoforge_installer_mirror_url 26.4.1.3-beta)" \
    "https://neoforged.forgecdn.net/releases/net/neoforged/neoforge/26.4.1.3-beta/neoforge-26.4.1.3-beta-installer.jar"

echo "[6] 加载器识别"
mkdir -p "$VERSIONS_DIR/1.0-forge" "$VERSIONS_DIR/1.0-neoforge" "$VERSIONS_DIR/neoforge-fallback"
printf '%s\n' '{"id":"1.0-forge","mainClass":"cpw.mods.bootstraplauncher.BootstrapLauncher","libraries":[{"name":"net.minecraftforge:forge:1.0:universal"}]}' \
    >"$VERSIONS_DIR/1.0-forge/1.0-forge.json"
printf '%s\n' '{"id":"1.0-neoforge","mainClass":"cpw.mods.bootstraplauncher.BootstrapLauncher","libraries":[{"name":"net.neoforged:neoforge:1.0"}]}' \
    >"$VERSIONS_DIR/1.0-neoforge/1.0-neoforge.json"
printf '%s\n' '{"id":"neoforge-fallback","mainClass":"example.Main","libraries":[]}' \
    >"$VERSIONS_DIR/neoforge-fallback/neoforge-fallback.json"
check_eq "Fabric 版本" "$(version_loader fabric-loader-0.1-1.0-test)" "fabric"
check_eq "Forge 版本" "$(version_loader 1.0-forge)" "forge"
check_eq "NeoForge 版本" "$(version_loader 1.0-neoforge)" "neoforge"
check_eq "NeoForge ID 回退识别" "$(version_loader neoforge-fallback)" "neoforge"
check_eq "原版版本" "$(version_loader 1.0-test)" "vanilla"

echo "[7] 微软账号存储与凭据"
CFG_ACCOUNT_TYPE=microsoft
CFG_MS_CLIENT_ID="11111111-2222-3333-4444-555555555555"
MS_ACC_CLIENT_ID="$CFG_MS_CLIENT_ID"
MS_ACC_REFRESH_TOKEN="dummy-refresh-token"
MS_ACC_MC_ACCESS_TOKEN="dummy-minecraft-access-token"
MS_ACC_MC_EXPIRES_AT=$(( $(date +%s) + 3600 ))
MS_ACC_UUID="0123456789abcdef0123456789abcdef"
MS_ACC_NAME="Alex"
MS_ACC_XUID="123456789"
if ms_account_save; then ok "保存微软账号文件"; else bad "保存微软账号文件"; fi
check_eq "账号文件权限" "$(stat -c %a "$MS_ACCOUNT_FILE")" "600"
if ms_account_load; then ok "读取微软账号文件"; else bad "读取微软账号文件"; fi
check_eq "读取名称" "$MS_ACC_NAME" "Alex"
check_eq "读取 UUID" "$MS_ACC_UUID" "0123456789abcdef0123456789abcdef"
check_eq "账号显示名" "$(ms_account_display_name)" "Alex（微软）"
CFG_ACCOUNT_TYPE=microsoft
if account_prepare_for_launch; then ok "微软账号准备启动凭据"; else bad "微软账号准备启动凭据"; fi
check_eq "微软账号名" "$ACCOUNT_NAME" "Alex"
check_eq "微软账号 UUID" "$ACCOUNT_UUID" "0123456789abcdef0123456789abcdef"
check_eq "微软账号令牌" "$ACCOUNT_ACCESS_TOKEN" "dummy-minecraft-access-token"
check_eq "微软账号 user_type" "$ACCOUNT_USER_TYPE" "msa"
check_eq "微软账号 XUID" "$ACCOUNT_XUID" "123456789"

placeholder_out=$(_substitute_placeholders '${auth_player_name}|${auth_uuid}|${auth_access_token}|${auth_session}|${user_type}|${auth_xuid}|${clientid}' 'CP')
check_eq "微软账号占位符替换" "$placeholder_out" \
    "Alex|0123456789abcdef0123456789abcdef|dummy-minecraft-access-token|dummy-minecraft-access-token|msa|123456789|11111111-2222-3333-4444-555555555555"
quoted=$(_quote_command_redacted --accessToken dummy-minecraft-access-token --session dummy-minecraft-access-token --username Alex)
check_contains "命令日志隐藏 accessToken" "$quoted" "--accessToken <redacted>"
check_contains "命令日志隐藏 session" "$quoted" "--session <redacted>"
if [[ $quoted == *dummy-minecraft-access-token* ]]; then
    bad "命令日志泄漏访问令牌"
else
    ok "命令日志不包含访问令牌"
fi

CFG_ACCOUNT_TYPE=offline
CFG_USERNAME=Steve
if account_prepare_for_launch; then ok "离线账号准备启动凭据"; else bad "离线账号准备启动凭据"; fi
check_eq "离线账号名" "$ACCOUNT_NAME" "Steve"
check_eq "离线账号 user_type" "$ACCOUNT_USER_TYPE" "legacy"
check_eq "离线账号令牌" "$ACCOUNT_ACCESS_TOKEN" "0"
check_eq "离线账号 UUID" "$ACCOUNT_UUID" "5627dd98-e6be-3c21-b8a8-e92344183641"
check_eq "离线账号显示名" "$(ms_account_display_name)" "Steve（离线）"

CFG_ACCOUNT_TYPE=microsoft
CFG_MS_CLIENT_ID="11111111-2222-3333-4444-555555555555"
save_config || bad "保存含微软配置的配置文件"
CFG_ACCOUNT_TYPE=offline
CFG_MS_CLIENT_ID=""
load_config
check_eq "配置读回 account_type" "$CFG_ACCOUNT_TYPE" "microsoft"
check_eq "配置读回 ms_client_id" "$CFG_MS_CLIENT_ID" "11111111-2222-3333-4444-555555555555"
ms_account_clear
if [[ ! -f $MS_ACCOUNT_FILE ]]; then ok "清除微软账号文件"; else bad "清除微软账号文件"; fi
CFG_ACCOUNT_TYPE=offline
CFG_MS_CLIENT_ID=""
save_config || true

echo "[8] aria2c 下载集成"
FAKE_BIN="$TEST_HOME/fakebin"
mkdir -p "$FAKE_BIN"
cat >"$FAKE_BIN/aria2c" <<'EOF'
#!/usr/bin/env bash
dir="."
out=""
args=("$@")
for ((i = 0; i < ${#args[@]}; i++)); do
    case ${args[$i]} in
        --dir=*) dir=${args[$i]#--dir=} ;;
        --out=*) out=${args[$i]#--out=} ;;
    esac
done
printf '%s\n' "${args[*]}" >>"${FAKE_ARIA2_LOG:-/dev/null}"
if [[ ${FAKE_ARIA2_FAIL:-0} == 1 ]]; then
    exit 1
fi
mkdir -p -- "$dir"
printf 'aria2-content' >"$dir/$out"
EOF
cat >"$FAKE_BIN/curl" <<'EOF'
#!/usr/bin/env bash
out=""
while (($#)); do
    case $1 in
        -o) out=$2; shift 2 ;;
        *) shift ;;
    esac
done
printf 'curl-content' >"$out"
printf 'curl\n' >>"${FAKE_CURL_LOG:-/dev/null}"
EOF
chmod +x "$FAKE_BIN/aria2c" "$FAKE_BIN/curl"
OLD_PATH=$PATH
PATH="$FAKE_BIN:$PATH"
export FAKE_ARIA2_LOG="$TEST_HOME/aria2c.log" FAKE_CURL_LOG="$TEST_HOME/curl.log"
: >"$FAKE_ARIA2_LOG"
: >"$FAKE_CURL_LOG"
if http_fetch "https://example.invalid/aria-test.bin" "$TEST_HOME/aria2/test.bin"; then
    ok "aria2c 被用于文件下载"
else
    bad "aria2c 被用于文件下载"
fi
check_eq "aria2c 下载内容" "$(cat -- "$TEST_HOME/aria2/test.bin" 2>/dev/null)" "aria2-content"
check_contains "aria2c 参数包含 allow-overwrite" "$(cat -- "$FAKE_ARIA2_LOG")" "--allow-overwrite=true"
check_contains "aria2c 参数包含目标目录" "$(cat -- "$FAKE_ARIA2_LOG")" "--dir=$TEST_HOME/aria2"
check_eq "aria2c 下载后转成字符串" "$(http_get_string "https://example.invalid/aria-get")" "aria2-content"
if FAKE_ARIA2_FAIL=1 http_fetch "https://example.invalid/aria-fallback.bin" "$TEST_HOME/aria2/fallback.bin"; then
    ok "aria2c 失败后回退"
else
    bad "aria2c 失败后回退"
fi
check_eq "回退下载器内容" "$(cat -- "$TEST_HOME/aria2/fallback.bin" 2>/dev/null)" "curl-content"
if [[ -s $FAKE_CURL_LOG ]]; then
    ok "回退调用 curl"
else
    bad "回退调用 curl"
fi
PATH=$OLD_PATH
unset FAKE_ARIA2_LOG FAKE_CURL_LOG FAKE_ARIA2_FAIL

echo "[9] 本地 UI 运行时检测"
UI_TEST_ROOT="$TEST_HOME/ui-deps"
mkdir -p "$UI_TEST_ROOT/tcltk/usr/bin" "$UI_TEST_ROOT/tcltk/usr/lib"
printf '#!/bin/sh\n' >"$UI_TEST_ROOT/tcltk/usr/bin/wish8.6"
chmod +x "$UI_TEST_ROOT/tcltk/usr/bin/wish8.6"
: >"$UI_TEST_ROOT/tcltk/usr/lib/libtk8.6.so"
OLD_DISPLAY=${DISPLAY-}
OLD_GUI_BACKEND=${GUI_BACKEND-}
export MC_LAUNCHER_UI_DEPS="$UI_TEST_ROOT"
DISPLAY=:test GUI_BACKEND=zenity
check_eq "本地 Tk wish 路径" "$(_ui_tk_wish)" "$UI_TEST_ROOT/tcltk/usr/bin/wish8.6"
if ui_tk_available; then ok "检测到本地 Tk 运行时"; else bad "未检测到本地 Tk 运行时"; fi
DISPLAY=:test GUI_BACKEND=auto
gui_detect auto >/dev/null
check_eq "auto 优先本地 Tk" "$GUI_BACKEND" "tk"
GUI_BACKEND=tui
if ui_tk_available; then bad "TUI 模式不应使用 Tk"; else ok "TUI 模式回退"; fi
GUI_BACKEND=zenity
DISPLAY=""
if ui_tk_available; then bad "无 DISPLAY 不应使用 Tk"; else ok "无 DISPLAY 回退"; fi
unset MC_LAUNCHER_UI_DEPS
if [[ -n $OLD_DISPLAY ]]; then DISPLAY=$OLD_DISPLAY; else unset DISPLAY; fi
if [[ -n $OLD_GUI_BACKEND ]]; then GUI_BACKEND=$OLD_GUI_BACKEND; else unset GUI_BACKEND; fi

# 所有测试完成后清理测试数据目录（保留 .tmp 由 .gitignore 忽略）
# rm -rf -- "$TEST_HOME"

echo
printf '通过 %d 项，失败 %d 项\n' "$pass" "$fail"
(( fail == 0 ))
