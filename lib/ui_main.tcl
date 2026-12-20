#!/usr/bin/env wish
# 启动器主窗口（本地 Tcl/Tk 运行时）。
# 参数: 账号文字、当前版本、内存 MB、按钮1..按钮4

encoding system utf-8

set FONT "Noto Sans CJK SC"
if {[lsearch -exact [font families] $FONT] < 0} {
    set FONT "Sans"
}
lassign $argv account_line current_version memory b1 b2 b3 b4
if {$current_version eq ""} { set current_version "未选择" }
if {$memory eq ""} { set memory "2048" }
if {$b1 eq ""} { set b1 "账号管理" }
if {$b2 eq ""} { set b2 "游戏实例管理" }
if {$b3 eq ""} { set b3 "资源管理" }
if {$b4 eq ""} { set b4 "设置" }

wm withdraw .
wm overrideredirect . 1
wm protocol . WM_DELETE_WINDOW {exit 1}
wm title . "启动器 - Bash Minecraft Launcher"

set BG "#1f1f1f"
set TITLE_BG "#2b2b2b"
set FG "#f2f2f2"
set MUTED "#c7c7c7"
set BTN_BG "#303030"
set BTN_ACTIVE "#3e3e3e"
set BORDER "#4a4a4a"
. configure -bg $BG

set root [frame .root -bg $BG -highlightthickness 1 -highlightbackground "#404040"]
pack $root -fill both -expand 1

set titlebar [frame $root.titlebar -bg $TITLE_BG -height 46]
pack $titlebar -fill x -side top
set titleLabel [label $titlebar.title -text "启动器 - Bash Minecraft Launcher" \
    -bg $TITLE_BG -fg $FG -font [list $FONT 11 bold] -anchor w -padx 18]
pack $titleLabel -side left -fill y
set closeBtn [button $titlebar.close -text "✕" -command {exit 1} \
    -bg $TITLE_BG -fg $FG -activebackground "#c42b1c" -activeforeground "#ffffff" \
    -relief flat -bd 0 -highlightthickness 0 -cursor hand2 \
    -font [list $FONT 13 bold] -width 3 -takefocus 0]
pack $closeBtn -side right -fill y

proc start_move {x y} {
    set ::drag_x $x
    set ::drag_y $y
    set ::win_x [winfo rootx .]
    set ::win_y [winfo rooty .]
}
proc drag_move {x y} {
    set nx [expr {$::win_x + $x - $::drag_x}]
    set ny [expr {$::win_y + $y - $::drag_y}]
    if {$nx < 0} { set nx 0 }
    if {$ny < 0} { set ny 0 }
    wm geometry . +${nx}+${ny}
}
foreach w [list $titlebar $titleLabel] {
    bind $w <ButtonPress-1> {start_move %X %Y}
    bind $w <B1-Motion> {drag_move %X %Y}
}

set content [frame $root.content -bg $BG -padx 34 -pady 22]
pack $content -fill both -expand 1
label $content.account -text "账号：$account_line" -bg $BG -fg $FG \
    -font [list $FONT 11] -anchor w
pack $content.account -fill x -anchor w
label $content.instance -text "当前版本：$current_version    内存：${memory} MB" \
    -bg $BG -fg $MUTED -font [list $FONT 10] -anchor w
pack $content.instance -fill x -anchor w -pady {4 0}
frame $content.sep -bg "#3a3a3a" -height 1
pack $content.sep -fill x -pady {16 18}

proc ::choose {label} {
    puts $label
    flush stdout
    exit 0
}

set buttons [frame $content.buttons -bg $BG]
pack $buttons -fill both -expand 1
set labels [list $b1 $b2 $b3 $b4]
for {set i 0} {$i < 4} {incr i} {
    set r [expr {$i / 2}]
    set c [expr {$i % 2}]
    set label [lindex $labels $i]
    set b [button $buttons.b$i -text $label -command [list ::choose $label] \
        -bg $BTN_BG -fg $FG -activebackground $BTN_ACTIVE -activeforeground "#ffffff" \
        -relief flat -bd 0 -highlightthickness 1 -highlightbackground $BORDER \
        -highlightcolor "#808080" -font [list $FONT 12] -cursor hand2 -takefocus 0 \
        -padx 10 -pady 18]
    grid $b -row $r -column $c -sticky nsew -padx 8 -pady 8
    grid columnconfigure $buttons $c -weight 1
    grid rowconfigure $buttons $r -weight 1
}
bind . <Escape> {exit 1}

wm geometry . 780x380
wm deiconify .
update idletasks
set sw [winfo screenwidth .]
set sh [winfo screenheight .]
set x [expr {($sw - 780) / 2}]
set y [expr {($sh - 380) / 2}]
if {$x < 0} { set x 0 }
if {$y < 0} { set y 0 }
wm geometry . 780x380+${x}+${y}
focus -force .
grab set .
