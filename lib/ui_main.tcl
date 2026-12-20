#!/usr/bin/env wish
# 启动器主窗口（本地 Tcl/Tk 运行时）。
# 参数: 账号文字、当前版本、内存 MB、按钮1..4、按钮说明1..4

encoding system utf-8

set FONT "Noto Sans CJK SC"
if {[lsearch -exact [font families] $FONT] < 0} {
    set FONT "Sans"
}

lassign $argv account_line current_version memory b1 b2 b3 b4 d1 d2 d3 d4
if {$current_version eq ""} { set current_version "未选择" }
if {$memory eq ""} { set memory "2048" }
if {$b1 eq ""} { set b1 "账号管理" }
if {$b2 eq ""} { set b2 "游戏实例管理" }
if {$b3 eq ""} { set b3 "资源管理" }
if {$b4 eq ""} { set b4 "设置" }
if {$d1 eq ""} { set d1 "登录、切换或退出微软账号" }
if {$d2 eq ""} { set d2 "启动游戏、安装加载器与查看日志" }
if {$d3 eq ""} { set d3 "安装与管理 Mod 等资源" }
if {$d4 eq ""} { set d4 "内存、Java、游戏目录与客户端 ID" }

wm withdraw .
wm overrideredirect . 1
wm protocol . WM_DELETE_WINDOW {exit 1}
wm title . "启动器 - Bash Minecraft Launcher"
wm resizable . 0 0

set BG "#12161c"
set TITLE_BG "#1a212b"
set STATUS_BG "#171f29"
set CARD_BG "#1c2430"
set CARD_HOVER "#263242"
set CARD_BORDER "#2a3646"
set CARD_HOVER_BORDER "#42618f"
set ICON_TILE "#24344d"
set ICON_TILE_HOVER "#2b4062"
set FG "#eef3f9"
set MUTED "#9ba8ba"
set ACCENT "#6ea8fe"
set CHEV "#5f6f88"
set CLOSE_HOVER "#d64545"
. configure -bg $BG

set script_dir [file dirname [file normalize [info script]]]
set asset_dir [file normalize [file join $script_dir .. assets ui]]

proc ::try_photo {path} {
    if {![file exists $path]} { return "" }
    if {[catch {image create photo -file $path} img]} { return "" }
    return $img
}

set icon_account [::try_photo [file join $asset_dir account.png]]
set icon_instances [::try_photo [file join $asset_dir instances.png]]
set icon_resources [::try_photo [file join $asset_dir resources.png]]
set icon_settings [::try_photo [file join $asset_dir settings.png]]
set logo_image [::try_photo [file join $asset_dir logo.png]]
if {$logo_image ne ""} { wm iconphoto . $logo_image }

# 圆角矩形（canvas polygon + 8 个角点）
proc ::roundrect {c x1 y1 x2 y2 r args} {
    if {$r > ($x2 - $x1) / 2} { set r [expr {($x2 - $x1) / 2}] }
    if {$r > ($y2 - $y1) / 2} { set r [expr {($y2 - $y1) / 2}] }
    set pts [list \
        $x1 [expr {$y1 + $r}] \
        [expr {$x1 + $r}] $y1 \
        [expr {$x2 - $r}] $y1 \
        $x2 [expr {$y1 + $r}] \
        $x2 [expr {$y2 - $r}] \
        [expr {$x2 - $r}] $y2 \
        [expr {$x1 + $r}] $y2 \
        $x1 [expr {$y2 - $r}]]
    $c create polygon {*}$pts -smooth true -splinesteps 24 {*}$args
}

proc ::choose {label} {
    puts $label
    flush stdout
    exit 0
}

proc ::start_move {x y} {
    set ::drag_x $x
    set ::drag_y $y
    set ::win_x [winfo rootx .]
    set ::win_y [winfo rooty .]
}
proc ::drag_move {x y} {
    set nx [expr {$::win_x + $x - $::drag_x}]
    set ny [expr {$::win_y + $y - $::drag_y}]
    if {$nx < 0} { set nx 0 }
    if {$ny < 0} { set ny 0 }
    wm geometry . +${nx}+${ny}
}

set root [frame .root -bg $BG -highlightthickness 1 -highlightbackground "#2a3340"]
pack $root -fill both -expand 1

set titlebar [frame $root.titlebar -bg $TITLE_BG -height 54]
pack $titlebar -fill x -side top
if {$logo_image ne ""} {
    set logoLabel [label $titlebar.logo -image $logo_image -bg $TITLE_BG -bd 0 -highlightthickness 0]
    pack $logoLabel -side left -padx {16 9} -pady 0
}
set titleLabel [label $titlebar.title -text "Bash Minecraft Launcher" \
    -bg $TITLE_BG -fg $FG -font [list $FONT 12 bold] -anchor w]
pack $titleLabel -side left -fill y
set closeBtn [button $titlebar.close -text "✕" -command {exit 1} \
    -bg $TITLE_BG -fg $FG -activebackground $CLOSE_HOVER -activeforeground "#ffffff" \
    -relief flat -bd 0 -highlightthickness 0 -cursor hand2 \
    -font [list $FONT 13 bold] -width 3 -takefocus 0]
pack $closeBtn -side right -fill y
frame $root.titleline -bg "#2a3340" -height 1
pack $root.titleline -fill x -side top

foreach w [list $titlebar $titleLabel] {
    bind $w <ButtonPress-1> {::start_move %X %Y}
    bind $w <B1-Motion> {::drag_move %X %Y}
}
if {$logo_image ne ""} {
    bind $logoLabel <ButtonPress-1> {::start_move %X %Y}
    bind $logoLabel <B1-Motion> {::drag_move %X %Y}
}

set content [frame $root.content -bg $BG -padx 28 -pady 22]
pack $content -fill both -expand 1

# 账号 / 当前版本状态条
set status [canvas $content.status -width 824 -height 76 -bg $BG -highlightthickness 0 -bd 0]
pack $status -fill x
::roundrect $status 1 1 823 75 18 -fill $STATUS_BG -outline "#293443" -width 1
::roundrect $status 24 22 28 54 2 -fill $ACCENT -outline ""
$status create text 44 26 -text "账号：$account_line" -anchor w -fill $FG -font [list $FONT 11]
$status create text 44 51 -text "当前版本：$current_version    ·    内存：${memory} MB" \
    -anchor w -fill $MUTED -font [list $FONT 9]

set heading [frame $content.heading -bg $BG]
pack $heading -fill x -pady {18 10}
label $heading.title -text "选择功能" -bg $BG -fg $FG -font [list $FONT 12 bold] -anchor w
pack $heading.title -side left
label $heading.hint -text "点击卡片直接打开" -bg $BG -fg $MUTED -font [list $FONT 9] -anchor e
pack $heading.hint -side right

set cards [frame $content.cards -bg $BG]
pack $cards -fill both -expand 1
set labels [list $b1 $b2 $b3 $b4]
set descs [list $d1 $d2 $d3 $d4]
set icons [list $icon_account $icon_instances $icon_resources $icon_settings]

proc ::card_hover {i} {
    set c $::card_widget($i)
    $c itemconfigure $::card_bg($i) -fill $::CARD_HOVER -outline $::CARD_HOVER_BORDER
    $c itemconfigure $::card_tile($i) -fill $::ICON_TILE_HOVER
    $c itemconfigure $::card_chev($i) -fill $::ACCENT
}
proc ::card_leave {i} {
    set c $::card_widget($i)
    $c itemconfigure $::card_bg($i) -fill $::CARD_BG -outline $::CARD_BORDER
    $c itemconfigure $::card_tile($i) -fill $::ICON_TILE
    $c itemconfigure $::card_chev($i) -fill $::CHEV
}

for {set i 0} {$i < 4} {incr i} {
    set r [expr {$i / 2}]
    set c [expr {$i % 2}]
    set label [lindex $labels $i]
    set desc [lindex $descs $i]
    set icon [lindex $icons $i]
    set cv [canvas $cards.card$i -width 396 -height 144 -bg $BG -highlightthickness 0 -bd 0 -cursor hand2]
    grid $cv -row $r -column $c -sticky nsew -padx 8 -pady 8
    set cardBg [::roundrect $cv 1 1 395 143 18 -fill $CARD_BG -outline $CARD_BORDER -width 1]
    set cardTile [::roundrect $cv 26 40 88 102 16 -fill $ICON_TILE -outline ""]
    if {$icon ne ""} {
        $cv create image 57 71 -image $icon
    }
    $cv create text 108 48 -text $label -anchor w -fill $FG -font [list $FONT 13 bold]
    $cv create text 108 80 -text $desc -anchor w -fill $MUTED -font [list $FONT 9] -width 246
    set cardChev [$cv create text 371 72 -text "›" -anchor e -fill $CHEV -font [list $FONT 19]]
    set ::card_widget($i) $cv
    set ::card_bg($i) $cardBg
    set ::card_tile($i) $cardTile
    set ::card_chev($i) $cardChev
    bind $cv <Enter> [list ::card_hover $i]
    bind $cv <Leave> [list ::card_leave $i]
    bind $cv <Button-1> [list ::choose $label]
}
grid columnconfigure $cards 0 -weight 1
grid columnconfigure $cards 1 -weight 1

bind . <Escape> {exit 1}

# 根据控件请求尺寸确定窗口高度，宽度固定为 880，然后居中。
update idletasks
set W 880
set H [winfo reqheight .root]
if {$H < 520} { set H 520 }
wm geometry . ${W}x${H}
wm deiconify .
update idletasks
set sw [winfo screenwidth .]
set sh [winfo screenheight .]
set x [expr {($sw - $W) / 2}]
set y [expr {($sh - $H) / 2}]
if {$x < 0} { set x 0 }
if {$y < 0} { set y 0 }
wm geometry . ${W}x${H}+${x}+${y}
focus -force .
grab set .
