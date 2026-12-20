# Tk 窗口位置记忆：主窗口和二级页面共用同一个锚点。
# 页面切换时新窗口继承上一页位置；位置保存在数据目录 cache 下。

if {![info exists ::save_window_on_exit]} {
    set ::save_window_on_exit 0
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
