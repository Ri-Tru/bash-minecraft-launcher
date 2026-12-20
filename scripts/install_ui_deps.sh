#!/usr/bin/env bash
# 安装启动器主窗口使用的本地 Tcl/Tk 运行时。
# 不调用 sudo，不安装系统包；文件全部放在仓库内的 .ui-deps/ 下。
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
DEPS_DIR="${MC_LAUNCHER_UI_DEPS:-$ROOT/.ui-deps}"
DEST="$DEPS_DIR/tcltk"

if [[ -x "$DEST/usr/bin/wish8.6" && -f "$DEST/usr/lib/libtk8.6.so" && -f "$DEST/usr/lib/libtcl8.6.so" ]]; then
    printf '本地 Tcl/Tk 运行时已存在: %s\n' "$DEST"
    exit 0
fi

command -v pacman >/dev/null 2>&1 || {
    echo "未找到 pacman，无法自动下载 Tcl/Tk。系统已有 wish8.6 时仍可使用；否则请安装 wish 后再试。" >&2
    exit 1
}
command -v curl >/dev/null 2>&1 || {
    echo "缺少 curl，无法下载 Tcl/Tk 包。" >&2
    exit 1
}
command -v tar >/dev/null 2>&1 || {
    echo "缺少 tar，无法解包 Tcl/Tk。" >&2
    exit 1
}

mkdir -p "$DEST" "$DEPS_DIR"
tmp="$DEPS_DIR/.download.$$"
mkdir -p "$tmp"
cleanup() { rm -rf -- "$tmp"; }
trap cleanup EXIT

for pkg in tcl tk; do
    url=$(pacman -Sp "$pkg" 2>/dev/null | head -n 1 || true)
    if [[ -z $url ]]; then
        printf '无法解析包 %s 的下载地址。\n' "$pkg" >&2
        exit 1
    fi
    file="$tmp/$pkg.pkg.tar.zst"
    printf '下载本地 UI 依赖: %s\n' "$url"
    curl -fL --retry 2 --connect-timeout 20 --max-time 900 -o "$file" "$url"
    tar --zstd -xf "$file" -C "$DEST"
done

if [[ ! -x "$DEST/usr/bin/wish8.6" || ! -f "$DEST/usr/lib/libtk8.6.so" || ! -f "$DEST/usr/lib/libtcl8.6.so" ]]; then
    echo "本地 Tcl/Tk 运行时安装不完整: $DEST" >&2
    exit 1
fi
printf '本地 Tcl/Tk 运行时已安装: %s\n' "$DEST"
printf '未修改系统包管理器，也未调用 sudo。\n'
