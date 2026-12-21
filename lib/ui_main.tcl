#!/usr/bin/env wish
# 启动器主窗口（本地 Tcl/Tk 运行时，HMCL 风格的侧边栏 + 场景背景）。
# 参数: 账号文字、实例摘要、程序版本、Java 状态、按钮1..5、说明1..5

encoding system utf-8

set ui_script_dir [file dirname [file normalize [info script]]]
source [file join $ui_script_dir ui_window_state.tcl]
source [file join $ui_script_dir ui_widgets.tcl]
set ::save_window_on_exit 1

set FONT "Noto Sans CJK SC"
if {[lsearch -exact [font families] $FONT] < 0} {
    if {[lsearch -exact [font families] "Unifont"] >= 0} {
        set FONT "Unifont"
    } else {
        set FONT "Sans"
    }
}

lassign $argv account_line instance_subtitle app_version java_status b1 b2 b3 b4 b5 d1 d2 d3 d4 d5
if {$instance_subtitle eq ""} { set instance_subtitle "未选择实例" }
if {$java_status eq ""} { set java_status "Java" }
if {$b1 eq ""} { set b1 "账号管理" }
if {$b2 eq ""} { set b2 "实例管理" }
if {$b3 eq ""} { set b3 "下载" }
if {$b4 eq ""} { set b4 "资源管理" }
if {$b5 eq ""} { set b5 "设置" }
if {$d1 eq ""} { set d1 "登录与切换账号" }
if {$d2 eq ""} { set d2 "启动与管理已安装的游戏实例" }
if {$d3 eq ""} { set d3 "下载与安装游戏及加载器" }
if {$d4 eq ""} { set d4 "Mod / 资源包 / 光影" }
if {$d5 eq ""} { set d5 "内存 / Java / 客户端 ID" }

set account_name "未登录"
set account_type "点击管理账号"
if {[regexp {^(.*)（离线）$} $account_line -> n]} {
    set account_name $n
    set account_type "离线账户"
} elseif {[regexp {^(.*)（微软）$} $account_line -> n]} {
    set account_name $n
    set account_type "微软账户"
} elseif {[regexp {^(.*)（需重新登录）$} $account_line -> n]} {
    set account_name $n
    set account_type "需重新登录"
} elseif {$account_line ne ""} {
    set account_name $account_line
}

wm withdraw .
wm protocol . WM_DELETE_WINDOW {::ui_quit 1}
wm title . "启动器 - Bash Minecraft Launcher"
wm resizable . 0 0

set BG "#1b2536"
set FG "#eef3fb"
set MUTED "#c2cde5"
set SECTION "#dce4f7"
set SIDEBAR_LINE "#b5c1dc"
set CHEV "#c8d3ea"
set LAUNCH_SUB "#e2e7ff"
. configure -bg $BG

set script_dir [file dirname [file normalize [info script]]]
set asset_dir [file normalize [file join $script_dir .. assets ui]]

proc ::try_photo {path} {
    if {![file exists $path]} { return "" }
    if {[catch {image create photo -file $path} img]} { return "" }
    return $img
}

set bg_image [::try_photo [file join $asset_dir background.png]]
set logo_image [::try_photo [file join $asset_dir app_icon_40.png]]
if {$logo_image eq ""} { set logo_image [::try_photo [file join $asset_dir logo_40.png]] }
if {$logo_image eq ""} { set logo_image [::try_photo [file join $asset_dir logo.png]] }
set avatar_frame_image [::try_photo [file join $asset_dir avatar_frame.png]]
set avatar_image [::try_photo [file join $asset_dir avatar_48.png]]
if {$avatar_image eq ""} { set avatar_image [::try_photo [file join $asset_dir avatar.png]] }
set icon_loader_default [::try_photo [file join $asset_dir loader_default_32.png]]
set icon_loader_fabric [::try_photo [file join $asset_dir loader_fabric_32.png]]
set icon_loader_forge [::try_photo [file join $asset_dir loader_forge_32.png]]
set icon_loader_neoforge [::try_photo [file join $asset_dir loader_neoforge_32.png]]
set _sub [string tolower $instance_subtitle]
if {$instance_subtitle eq "未选择实例"} {
    set icon_instances ""
} elseif {[string first "neoforge" $_sub] >= 0} {
    set icon_instances $icon_loader_neoforge
} elseif {[string first "forge" $_sub] >= 0} {
    set icon_instances $icon_loader_forge
} elseif {[string first "fabric" $_sub] >= 0} {
    set icon_instances $icon_loader_fabric
} else {
    set icon_instances $icon_loader_default
}
if {$icon_instances eq ""} {
    set icon_instances [::try_photo [file join $asset_dir instances_32.png]]
    if {$icon_instances eq ""} { set icon_instances [::try_photo [file join $asset_dir instances.png]] }
}
set icon_resources [::try_photo [file join $asset_dir chest_32.png]]
if {$icon_resources eq ""} { set icon_resources [::try_photo [file join $asset_dir resources_32.png]] }
if {$icon_resources eq ""} { set icon_resources [::try_photo [file join $asset_dir resources.png]] }
set icon_settings [::try_photo [file join $asset_dir torch_32.png]]
if {$icon_settings eq ""} { set icon_settings [::try_photo [file join $asset_dir settings_32.png]] }
if {$icon_settings eq ""} { set icon_settings [::try_photo [file join $asset_dir settings.png]] }
set icon_download [::try_photo [file join $asset_dir download_32.png]]
set icon_java [::try_photo [file join $asset_dir java_24.png]]
if {$logo_image ne ""} { wm iconphoto . $logo_image }

proc ::choose {label} {
    ::ui_emit_result $label
}

set root [frame .root -bg $BG -highlightthickness 0]
pack $root -fill both -expand 1

# 主内容：场景背景 + 侧边栏 + 启动按钮
set canvas [canvas $root.content -width 1080 -height 606 -bg $BG -highlightthickness 0 -bd 0]
pack $canvas -fill both -expand 1
set ::c $canvas
if {$bg_image ne ""} {
    $canvas create image 0 0 -anchor nw -image $bg_image
}

set ::hitboxes {}
set ::nav_shape(account) ""
set ::nav_shape(instance) ""
set ::nav_shape(download) ""
set ::nav_shape(resource) ""
set ::nav_shape(settings) ""
set ::hover_key ""

# 侧边栏按钮背景直接绘制
lassign [::ui_button_colors secondary normal] nav_fill nav_outline
set ::nav_shape(account) [::ui_round_rect $canvas 14 64 242 64 12 $nav_fill $nav_outline]
set ::nav_shape(instance) [::ui_round_rect $canvas 14 202 242 50 12 $nav_fill $nav_outline]
set ::nav_shape(download) [::ui_round_rect $canvas 14 266 242 50 12 $nav_fill $nav_outline]
set ::nav_shape(resource) [::ui_round_rect $canvas 14 330 242 50 12 $nav_fill $nav_outline]
set ::nav_shape(settings) [::ui_round_rect $canvas 14 448 242 50 12 $nav_fill $nav_outline]

# 账户
$canvas create text 24 30 -anchor nw -text "账户" -fill $SECTION -font [list $FONT 9 bold]
$canvas create line 24 52 246 52 -fill $SIDEBAR_LINE -width 1
if {$avatar_frame_image ne ""} {
    $canvas create image 22 70 -anchor nw -image $avatar_frame_image
}
if {$avatar_image ne ""} { $canvas create image 24 72 -anchor nw -image $avatar_image }
$canvas create text 88 74 -anchor nw -text $account_name -fill $FG -font [list $FONT 11 bold]
$canvas create text 88 97 -anchor nw -text $account_type -fill $MUTED -font [list $FONT 9]
$canvas create text 242 96 -anchor e -text "›" -fill $CHEV -font [list $FONT 18]
lappend ::hitboxes [list 14 64 256 128 account $b1]

# 游戏
$canvas create text 24 166 -anchor nw -text "游戏" -fill $SECTION -font [list $FONT 9 bold]
$canvas create line 24 188 246 188 -fill $SIDEBAR_LINE -width 1
if {$icon_instances ne ""} { $canvas create image 24 211 -anchor nw -image $icon_instances }
$canvas create text 64 206 -anchor nw -text $b2 -fill $FG -font [list $FONT 11]
$canvas create text 64 229 -anchor nw -text $instance_subtitle -fill $MUTED -font [list $FONT 9]
lappend ::hitboxes [list 14 202 256 252 instance $b2]

if {$icon_download ne ""} { $canvas create image 24 275 -anchor nw -image $icon_download }
$canvas create text 64 270 -anchor nw -text $b3 -fill $FG -font [list $FONT 11]
$canvas create text 64 293 -anchor nw -text $d3 -fill $MUTED -font [list $FONT 9]
lappend ::hitboxes [list 14 266 256 316 download $b3]

if {$icon_resources ne ""} { $canvas create image 24 339 -anchor nw -image $icon_resources }
$canvas create text 64 334 -anchor nw -text $b4 -fill $FG -font [list $FONT 11]
$canvas create text 64 357 -anchor nw -text $d4 -fill $MUTED -font [list $FONT 9]
lappend ::hitboxes [list 14 330 256 380 resource $b4]

# 通用
$canvas create text 24 412 -anchor nw -text "通用" -fill $SECTION -font [list $FONT 9 bold]
$canvas create line 24 434 246 434 -fill $SIDEBAR_LINE -width 1
if {$icon_settings ne ""} { $canvas create image 24 457 -anchor nw -image $icon_settings }
$canvas create text 64 452 -anchor nw -text $b5 -fill $FG -font [list $FONT 11]
$canvas create text 64 475 -anchor nw -text $d5 -fill $MUTED -font [list $FONT 9]
lappend ::hitboxes [list 14 448 256 498 settings $b5]

set java_text_x 58
if {$icon_java ne ""} {
    $canvas create image 24 532 -anchor nw -image $icon_java
} else {
    set java_text_x 24
}
$canvas create text $java_text_x 544 -anchor w -text $java_status -fill "#c6d0e8" -font [list $FONT 9]

if {$app_version ne ""} {
    $canvas create text 24 586 -anchor sw -text "v$app_version" -fill "#c6d0e8" -font [list $FONT 9]
}

# 启动按钮
lassign [::ui_button_colors primary normal] launch_fill launch_outline
set ::launch_bg [::ui_round_rect $canvas 736 494 318 86 12 $launch_fill $launch_outline]
lassign [::ui_button_colors tile normal] tile_fill tile_outline
set ::launch_tile [::ui_round_rect $canvas 982 512 56 50 12 $tile_fill $tile_outline]
set ::launch_play [$canvas create polygon 1004 529 1004 544 1018 536 -fill "#ffffff" -outline ""]
$canvas create text 760 520 -anchor w -text "启动游戏" -fill "#ffffff" -font [list $FONT 15 bold]
$canvas create text 760 549 -anchor w -text $instance_subtitle -fill $LAUNCH_SUB -font [list $FONT 9]
lappend ::hitboxes [list 736 494 1054 580 launch "启动游戏"]

proc ::launch_hover {on} {
    set state [expr {$on ? "hover" : "normal"}]
    ::ui_set_shape_colors $::c $::launch_bg primary $state
    ::ui_set_shape_colors $::c $::launch_tile tile $state
}

proc ::motion {x y} {
    set key ""
    foreach h $::hitboxes {
        lassign $h x1 y1 x2 y2 k label
        if {$x >= $x1 && $x <= $x2 && $y >= $y1 && $y <= $y2} {
            set key $k
            break
        }
    }
    if {$key eq $::hover_key} { return }
    if {$::hover_key ne ""} {
        if {$::hover_key eq "launch"} {
            ::launch_hover 0
        } elseif {[info exists ::nav_shape($::hover_key)] && $::nav_shape($::hover_key) ne ""} {
            ::ui_set_shape_colors $::c $::nav_shape($::hover_key) secondary normal
        }
    }
    set ::hover_key $key
    if {$key ne ""} {
        if {$key eq "launch"} {
            ::launch_hover 1
        } elseif {[info exists ::nav_shape($key)] && $::nav_shape($key) ne ""} {
            ::ui_set_shape_colors $::c $::nav_shape($key) secondary hover
        }
        $::c configure -cursor hand2
    } else {
        $::c configure -cursor ""
    }
}

proc ::click {x y} {
    foreach h $::hitboxes {
        lassign $h x1 y1 x2 y2 key label
        if {$x >= $x1 && $x <= $x2 && $y >= $y1 && $y <= $y2} {
            ::choose $label
        }
    }
}

bind $canvas <Motion> {::motion %x %y}
bind $canvas <Leave> {::motion -1 -1}
bind $canvas <Button-1> {::click %x %y}
bind . <Escape> {::ui_quit 1}

# 根据内容尺寸居中窗口。
update idletasks
set W 1080
set H [winfo reqheight .root]
if {$H < 606} { set H 606 }
set anchor [::initial_window_position $W $H]
wm geometry . ${W}x${H}
wm deiconify .
update idletasks
if {[llength $anchor] == 2} {
    lassign $anchor x y
} else {
    set sw [winfo screenwidth .]
    set sh [winfo screenheight .]
    set x [expr {($sw - $W) / 2}]
    set y [expr {($sh - $H) / 2}]
    if {$x < 0} { set x 0 }
    if {$y < 0} { set y 0 }
}
wm geometry . ${W}x${H}+${x}+${y}
::remember_window_offset $x $y
after 100 [list ::remember_window_offset $x $y]
raise .
after 50 ::signal_window_ready
focus -force .
