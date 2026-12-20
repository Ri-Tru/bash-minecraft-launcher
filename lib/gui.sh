#!/usr/bin/env bash
# gui.sh - 图形界面后端：本地 Tk 优先，回退 zenity / yad / kdialog / 终端。

GUI_BACKEND="tui"
GUI_LIST_WIDTH=900
GUI_LIST_HEIGHT=680
GUI_BUTTON_WIDTH=780

gui_detect() {
    local want=${1:-${MC_LAUNCHER_BACKEND:-auto}}
    case $want in
        auto)
            local candidate
            if declare -F _ui_tk_runtime_available >/dev/null 2>&1 && _ui_tk_runtime_available; then
                GUI_BACKEND="tk"
                return 0
            fi
            for candidate in zenity yad kdialog; do
                if command -v "$candidate" >/dev/null 2>&1; then
                    GUI_BACKEND=$candidate
                    return 0
                fi
            done
            GUI_BACKEND="tui"
            return 1
            ;;
        zenity|yad|kdialog)
            if command -v "$want" >/dev/null 2>&1; then
                GUI_BACKEND=$want
                return 0
            fi
            return 1
            ;;
        tk)
            if declare -F _ui_tk_runtime_available >/dev/null 2>&1 && _ui_tk_runtime_available; then
                GUI_BACKEND="tk"
                return 0
            fi
            return 1
            ;;
        tui)
            GUI_BACKEND="tui"
            return 0
            ;;
        *)
            return 1
            ;;
    esac
}

# 首次设置和单页设置使用 zenity 4.x 的 forms 表单；不支持时退回逐项输入。
zenity_forms_available() {
    local form_help
    [[ $GUI_BACKEND == zenity ]] || return 1
    have zenity || return 1
    form_help=$(zenity --help-forms 2>/dev/null) || return 1
    [[ $form_help == *--add-entry* ]] || return 1
    return 0
}

_gui_title() {
    printf '%s - %s' "$1" "$APP_NAME"
}

_tui_prompt() {
    local prompt=$1
    if [[ -r /dev/tty ]]; then
        printf '%s' "$prompt" >/dev/tty
        IFS= read -r _TUI_REPLY </dev/tty
    else
        printf '%s' "$prompt" >&2
        IFS= read -r _TUI_REPLY
    fi
}

# ---------------------------------------------------------------------------
# 消息框
# ---------------------------------------------------------------------------

gui_info() {
    local title=$1 message=${2:-}
    message=${message//\\n/$'\n'}
    if (( ${UI_TK_DIALOGS:-0} )); then
        ui_tk_gui_info "$title" "$message"
        return 0
    fi
    case $GUI_BACKEND in
        zenity)
            zenity --info --title="$(_gui_title "$title")" --text="$message" \
                --no-markup --width=460 >/dev/null 2>&1
            ;;
        yad)
            yad --info --title="$(_gui_title "$title")" --text="$message" \
                --width=460 --button="确定:0" >/dev/null 2>&1
            ;;
        kdialog)
            kdialog --title "$(_gui_title "$title")" --msgbox "$message" >/dev/null 2>&1
            ;;
        *)
            printf '\n[%s]\n%s\n' "$title" "$message"
            ;;
    esac
    return 0
}

gui_error() {
    local title=$1 message=${2:-}
    message=${message//\\n/$'\n'}
    if (( ${UI_TK_DIALOGS:-0} )); then
        ui_tk_gui_error "$title" "$message"
        return 0
    fi
    case $GUI_BACKEND in
        zenity)
            zenity --error --title="$(_gui_title "$title")" --text="$message" \
                --no-markup --width=520 >/dev/null 2>&1
            ;;
        yad)
            yad --error --title="$(_gui_title "$title")" --text="$message" \
                --width=520 --button="确定:0" >/dev/null 2>&1
            ;;
        kdialog)
            kdialog --title "$(_gui_title "$title")" --error "$message" >/dev/null 2>&1
            ;;
        *)
            printf '\n[错误] %s\n%s\n' "$title" "$message" >&2
            ;;
    esac
    return 0
}

# gui_yesno <标题> <消息>；返回 0 表示“是”。
gui_yesno() {
    local title=$1 message=${2:-}
    message=${message//\\n/$'\n'}
    if (( ${UI_TK_DIALOGS:-0} )); then
        ui_tk_gui_yesno "$title" "$message"
        return $?
    fi
    case $GUI_BACKEND in
        zenity)
            zenity --question --title="$(_gui_title "$title")" --text="$message" \
                --no-markup --width=480 --ok-label="确定" --cancel-label="取消" \
                >/dev/null 2>&1
            return $?
            ;;
        yad)
            yad --question --title="$(_gui_title "$title")" --text="$message" \
                --width=480 --button="确定:0" --button="取消:1" >/dev/null 2>&1
            return $?
            ;;
        kdialog)
            kdialog --title "$(_gui_title "$title")" --yesno "$message" >/dev/null 2>&1
            return $?
            ;;
        *)
            _TUI_REPLY=""
            _tui_prompt "$message [y/N] " || return 1
            case $_TUI_REPLY in
                y|Y|yes|YES|是) return 0 ;;
                *) return 1 ;;
            esac
            ;;
    esac
}

# gui_input <标题> <提示> [默认值]；结果写到 stdout，取消返回 1。
gui_input() {
    local title=$1 prompt=$2 default=${3:-}
    prompt=${prompt//\\n/$'\n'}
    if (( ${UI_TK_DIALOGS:-0} )); then
        ui_tk_gui_input "$title" "$prompt" "$default"
        return $?
    fi
    case $GUI_BACKEND in
        zenity)
            zenity --entry --title="$(_gui_title "$title")" --text="$prompt" \
                --entry-text="$default" --width=500 2>/dev/null
            return $?
            ;;
        yad)
            yad --entry --title="$(_gui_title "$title")" --text="$prompt" \
                --entry-text="$default" --width=500 2>/dev/null
            return $?
            ;;
        kdialog)
            kdialog --title "$(_gui_title "$title")" --inputbox "$prompt" "$default" 2>/dev/null
            return $?
            ;;
        *)
            _TUI_REPLY=""
            if [[ -n $default ]]; then
                _tui_prompt "$prompt [$default]: " || return 1
            else
                _tui_prompt "$prompt: " || return 1
            fi
            if [[ -z $_TUI_REPLY ]]; then
                printf '%s' "$default"
            else
                printf '%s' "$_TUI_REPLY"
            fi
            return 0
            ;;
    esac
}

# gui_text <标题> <文件>
gui_text() {
    local title=$1 file=$2
    if (( ${UI_TK_DIALOGS:-0} )); then
        ui_tk_gui_text "$title" "$file"
        return 0
    fi
    case $GUI_BACKEND in
        zenity)
            zenity --text-info --title="$(_gui_title "$title")" --filename="$file" \
                --width=940 --height=600 --font="Monospace 10" >/dev/null 2>&1
            ;;
        yad)
            yad --text-info --title="$(_gui_title "$title")" --filename="$file" \
                --width=940 --height=600 --button="关闭:0" >/dev/null 2>&1
            ;;
        kdialog)
            kdialog --title "$(_gui_title "$title")" --textbox "$file" 940 600 >/dev/null 2>&1
            ;;
        *)
            printf '\n===== %s =====\n' "$title"
            if [[ -f $file ]]; then
                cat -- "$file"
            else
                printf '（文件不存在: %s）\n' "$file"
            fi
            ;;
    esac
    return 0
}

# gui_file_open <标题> <起始目录>；返回所选文件路径，取消返回 1。
gui_file_open() {
    local title=$1 start_dir=${2:-$HOME}
    if (( ${UI_TK_DIALOGS:-0} )); then
        ui_tk_gui_file_open "$title" "$start_dir"
        return $?
    fi
    case $GUI_BACKEND in
        zenity)
            zenity --file-selection --title="$(_gui_title "$title")" \
                --filename="$start_dir/" \
                --file-filter="Mod 文件 (*.jar) | *.jar" \
                --file-filter="所有文件 | *" 2>/dev/null
            return $?
            ;;
        yad)
            yad --file --title="$(_gui_title "$title")" --filename="$start_dir/" \
                --file-filter="*.jar | Mod 文件 (*.jar)" 2>/dev/null
            return $?
            ;;
        kdialog)
            kdialog --title "$(_gui_title "$title")" \
                --getopenfilename "$start_dir" "*.jar|Mod 文件 (*.jar)" 2>/dev/null
            return $?
            ;;
        *)
            _TUI_REPLY=""
            _tui_prompt "Mod 文件路径: " || return 1
            [[ -n $_TUI_REPLY ]] || return 1
            printf '%s' "$_TUI_REPLY"
            return 0
            ;;
    esac
}

# ---------------------------------------------------------------------------
# 列表选择
# ---------------------------------------------------------------------------
# 用法: rows | gui_list <标题> <提示> <列1> <列2> ...
# 每行以 TAB 分隔；返回被选中行的第一列。取消或无数据返回 1。
gui_list() {
    local title=$1 prompt=$2
    shift 2
    prompt=${prompt//\\n/$'\n'}
    if (( ${UI_TK_DIALOGS:-0} )); then
        ui_tk_gui_list "$title" "$prompt" "$@"
        return $?
    fi
    local -a headers=("$@") raw=() cells=() flat=() args=()
    local row ncols=${#headers[@]} i count=0 choice idx

    while IFS= read -r row || [[ -n ${row:-} ]]; do
        [[ -n $row ]] || continue
        raw+=("$row")
        ((count++))
    done
    (( count > 0 )) || return 1

    # 规范化列数，缺列用 "-" 补齐，多余的截断
    for row in "${raw[@]}"; do
        IFS=$'\t' read -r -a cells <<<"$row"
        while (( ${#cells[@]} < ncols )); do
            cells+=("-")
        done
        flat+=("${cells[@]:0:ncols}")
    done

    case $GUI_BACKEND in
        zenity)
            args=(--list --title="$(_gui_title "$title")" --text="$prompt"
                --width="${GUI_LIST_WIDTH:-900}" --height="${GUI_LIST_HEIGHT:-680}"
                --print-column=1)
            for row in "${headers[@]}"; do
                args+=("--column=$row")
            done
            zenity "${args[@]}" "${flat[@]}" 2>/dev/null
            return $?
            ;;
        yad)
            args=(--list --title="$(_gui_title "$title")" --text="$prompt"
                --width="${GUI_LIST_WIDTH:-900}" --height="${GUI_LIST_HEIGHT:-680}"
                --print-column=1)
            for row in "${headers[@]}"; do
                args+=("--column=$row")
            done
            yad "${args[@]}" "${flat[@]}" 2>/dev/null
            return $?
            ;;
        kdialog)
            args=(--title "$(_gui_title "$title")" --menu "$prompt")
            for row in "${raw[@]}"; do
                IFS=$'\t' read -r -a cells <<<"$row"
                local first=${cells[0]:--}
                local rest=""
                for ((i = 1; i < ${#cells[@]}; i++)); do
                    if [[ -n ${cells[$i]:-} ]]; then
                        rest+="${cells[$i]} | "
                    fi
                done
                rest=${rest% | }
                # kdialog --menu 的第二个参数是显示文本，第一个参数是返回值。
                # 把操作名也放进显示文本，避免只看到说明而看不到操作名。
                args+=("$first" "$first${rest:+ | $rest}")
            done
            kdialog "${args[@]}" 2>/dev/null
            return $?
            ;;
        *)
            printf '\n===== %s =====\n%s\n' "$title" "$prompt"
            idx=0
            for row in "${raw[@]}"; do
                ((idx++))
                IFS=$'\t' read -r -a cells <<<"$row"
                printf ' %2d) %s' "$idx" "${cells[0]:--}"
                for ((i = 1; i < ${#cells[@]}; i++)); do
                    printf '  |  %s' "${cells[$i]}"
                done
                printf '\n'
            done
            _TUI_REPLY=""
            _tui_prompt "请输入编号 (q 取消): " || return 1
            case $_TUI_REPLY in
                q|Q|"") return 1 ;;
            esac
            [[ $_TUI_REPLY =~ ^[0-9]+$ ]] || return 1
            (( _TUI_REPLY >= 1 && _TUI_REPLY <= count )) || return 1
            row=${raw[$((_TUI_REPLY - 1))]}
            IFS=$'\t' read -r -a cells <<<"$row"
            printf '%s\n' "${cells[0]:--}"
            return 0
            ;;
    esac
}

# 与 gui_list 相同，但允许传入第一列到图标文件的映射（仅 Tk 后端显示图标）。
gui_list_icons() {
    local icon_map=$1
    shift
    local title=$1 prompt=$2
    shift 2
    prompt=${prompt//\\n/$'\n'}
    if (( ${UI_TK_DIALOGS:-0} )); then
        ui_tk_gui_list_icons "$icon_map" "$title" "$prompt" "$@"
    else
        gui_list "$title" "$prompt" "$@"
    fi
}

# 用法: gui_buttons <标题> <提示> <按钮1> <按钮2> ...
# 显示可直接点击的按钮对话框，返回被点击按钮的文字；关闭窗口或取消返回 1。
gui_buttons() {
    local title=$1 prompt=$2
    shift 2
    prompt=${prompt//\\n/$'\n'}
    if (( ${UI_TK_DIALOGS:-0} )); then
        ui_tk_gui_buttons "$title" "$prompt" "$@"
        return $?
    fi
    local -a labels=("$@")
    local n=${#labels[@]} b rc out i
    (( n > 0 )) || return 1

    case $GUI_BACKEND in
        zenity)
            local -a args=(--question --title="$(_gui_title "$title")" --text="$prompt"
                --icon=applications-games --width="${GUI_BUTTON_WIDTH:-780}" --switch)
            for b in "${labels[@]}"; do
                args+=("--extra-button=$b")
            done
            out=$(zenity "${args[@]}" 2>/dev/null)
            [[ -n $out ]] || return 1
            printf '%s' "$out"
            return 0
            ;;
        yad)
            local -a args=(--question --title="$(_gui_title "$title")" --text="$prompt"
                --width="${GUI_BUTTON_WIDTH:-780}")
            i=1
            for b in "${labels[@]}"; do
                args+=("--button=$b:$i")
                (( i++ ))
            done
            yad "${args[@]}" >/dev/null 2>&1
            rc=$?
            if (( rc >= 1 && rc <= n )); then
                printf '%s' "${labels[$((rc - 1))]}"
                return 0
            fi
            return 1
            ;;
        *)
            out=$(printf '%s\n' "${labels[@]}" | gui_list "$title" "$prompt" "操作") || return 1
            printf '%s' "$out"
            return 0
            ;;
    esac
}

# ---------------------------------------------------------------------------
# 进度窗口：从 stdin 读取 progress 协议（"# 文本" 与 "0-100"）
# ---------------------------------------------------------------------------

gui_progress() {
    local title=$1 line
    if (( ${UI_TK_DIALOGS:-0} )); then
        ui_tk_gui_progress "$title"
        return $?
    fi
    case $GUI_BACKEND in
        zenity)
            zenity --progress --title="$(_gui_title "$title")" --text="准备中..." \
                --percentage=0 --auto-close --width=480 --no-cancel 2>/dev/null
            ;;
        yad)
            yad --progress --title="$(_gui_title "$title")" --text="准备中..." \
                --percentage=0 --auto-close --width=480 --no-buttons 2>/dev/null
            ;;
        kdialog)
            local tool obj
            tool=$(command -v qdbus6 2>/dev/null || command -v qdbus-qt6 2>/dev/null || command -v qdbus 2>/dev/null)
            if [[ -z $tool ]]; then
                # 没有 qdbus 时无法更新 kdialog 进度条，至少把任务日志写到终端
                while IFS= read -r line; do
                    [[ $line == '#'* ]] && printf '%s\n' "${line#\# }"
                done
                return 0
            fi
            obj=$(kdialog --title "$(_gui_title "$title")" --progressbar "准备中..." 100 2>/dev/null) || {
                while IFS= read -r line; do :; done
                return 1
            }
            while IFS= read -r line; do
                if [[ $line =~ ^[0-9]+$ ]]; then
                    "$tool" "$obj" SetValue "$line" >/dev/null 2>&1 || true
                elif [[ $line == '#'* ]]; then
                    "$tool" "$obj" SetText "${line#\# }" >/dev/null 2>&1 || true
                fi
            done
            "$tool" "$obj" Close >/dev/null 2>&1 || true
            ;;
        *)
            while IFS= read -r line; do
                case $line in
                    '#'*) printf '== %s\n' "${line#\# }" ;;
                    '') ;;
                    *) printf '   [%s%%]\n' "$line" ;;
                esac
            done
            ;;
    esac
    return 0
}
