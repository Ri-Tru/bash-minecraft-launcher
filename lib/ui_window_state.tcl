# Tk 窗口位置记忆：主窗口和二级页面共用同一个锚点。
# 页面切换时新窗口继承上一页位置；位置保存在数据目录 cache 下。

if {![info exists ::save_window_on_exit]} {
    set ::save_window_on_exit 0
}
if {![info exists ::handoff_active]} {
    set ::handoff_active 0
}

proc ::ui_window_state_file {} {
    if {[info exists ::env(UI_WINDOW_STATE_FILE)] && $::env(UI_WINDOW_STATE_FILE) ne ""} {
        return $::env(UI_WINDOW_STATE_FILE)
    }
    return ""
}

proc ::read_window_anchor {} {
    set path [::ui_window_state_file]
    if {$path eq "" || ![file exists $path]} { return "" }
    if {[catch {set f [open $path r]}]} { return "" }
    set line [gets $f]
    close $f
    set parts [split [string trim $line]]
    if {[llength $parts] < 2} { return "" }
    lassign $parts x y
    if {![string is integer -strict $x] || ![string is integer -strict $y]} {
        return ""
    }
    return [list $x $y]
}

proc ::save_window_position {} {
    set path [::ui_window_state_file]
    if {$path eq ""} { return }
    if {![winfo exists .] || ![winfo viewable .]} { return }
    set x [winfo rootx .]
    set y [winfo rooty .]
    # wm geometry 的 x/y 是窗口外框位置；原生标题栏下必须保存它，
    # 否则下一页会把客户区坐标当成外框坐标，逐次向右下漂移。
    if {[regexp {^[0-9]+x[0-9]+\+([0-9]+)\+([0-9]+)$} [wm geometry .] -> gx gy]} {
        set x $gx
        set y $gy
    }
    set w [winfo width .]
    set h [winfo height .]
    if {[catch {file mkdir [file dirname $path]}]} { return }
    if {[catch {open $path w} f]} { return }
    puts $f "$x $y $w $h"
    close $f
}

proc ::initial_window_position {width height} {
    set anchor [::read_window_anchor]
    if {[llength $anchor] < 2} { return "" }
    lassign $anchor x y
    set sw [winfo screenwidth .]
    set sh [winfo screenheight .]
    set maxx [expr {$sw - $width}]
    set maxy [expr {$sh - $height}]
    if {$maxx < 0} { set maxx 0 }
    if {$maxy < 0} { set maxy 0 }
    if {$x < 0} { set x 0 }
    if {$y < 0} { set y 0 }
    if {$x > $maxx} { set x $maxx }
    if {$y > $maxy} { set y $maxy }
    return [list $x $y]
}

proc ::window_ready_file {} {
    if {[info exists ::env(UI_WINDOW_READY_FILE)] && $::env(UI_WINDOW_READY_FILE) ne ""} {
        return $::env(UI_WINDOW_READY_FILE)
    }
    return ""
}

# 新页面显示完成后写入 ready 标记，通知仍在屏幕上的旧页面退出。
proc ::signal_window_ready {} {
    set path [::window_ready_file]
    if {$path eq ""} { return }
    if {[catch {file mkdir [file dirname $path]}]} { return }
    if {[catch {open $path w} f]} { return }
    puts $f [pid]
    close $f
}

proc ::handoff_prepare {} {
    set path [::window_ready_file]
    if {$path eq ""} { return "" }
    # 页面当前所在位置要立即写盘，供即将打开的下一页继承。
    if {[info exists ::save_window_on_exit] && $::save_window_on_exit} {
        catch {::save_window_position}
        set ::save_window_on_exit 0
    }
    catch {grab release .}
    catch {file delete -force $path}
    return $path
}

proc ::handoff_begin {path} {
    set ::handoff_active 1
    set ::handoff_ready_file $path
    set timeout 300000
    if {[info exists ::env(UI_HANDOFF_TIMEOUT_MS)] &&
        [string is integer -strict $::env(UI_HANDOFF_TIMEOUT_MS)]} {
        set timeout $::env(UI_HANDOFF_TIMEOUT_MS)
    }
    set ::handoff_deadline [expr {[clock milliseconds] + $timeout}]
    after 20 ::handoff_poll
}

proc ::handoff_poll {} {
    if {![info exists ::handoff_ready_file]} { exit 0 }
    if {[file exists $::handoff_ready_file] ||
        [clock milliseconds] >= $::handoff_deadline} {
        exit 0
    }
    after 20 ::handoff_poll
}

proc ::ui_emit_result {text} {
    if {$::handoff_active} { return }
    set path [::handoff_prepare]
    puts $text
    flush stdout
    if {$path eq ""} { exit 0 }
    ::handoff_begin $path
}

proc ::ui_cancel {{code 1}} {
    if {$::handoff_active} { return }
    if {[info exists ::save_window_on_exit] && $::save_window_on_exit &&
        [info exists ::env(UI_WINDOW_STATUS_FILE)] &&
        $::env(UI_WINDOW_STATUS_FILE) ne ""} {
        set path [::handoff_prepare]
        if {[catch {open $::env(UI_WINDOW_STATUS_FILE) w} f]} { exit $code }
        puts $f $code
        close $f
        if {$path ne ""} {
            ::handoff_begin $path
            return
        }
    }
    exit $code
}

proc ::ui_quit {{code 1}} {
    if {$::handoff_active} { return }
    exit $code
}

# Tcl 的 exit 被包装后，所有 close/back/取消路径退出前都会保存位置。
if {![llength [info commands ::ui_exit_orig]]} {
    rename exit ::ui_exit_orig
}
proc exit {{code 0}} {
    if {[info exists ::save_window_on_exit] && $::save_window_on_exit} {
        catch {::save_window_position}
    }
    ::ui_exit_orig $code
}
