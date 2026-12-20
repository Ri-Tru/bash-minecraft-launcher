#!/usr/bin/env wish
# 二级页面 / 对话框（本地 Tcl/Tk 运行时）。
# 与主窗口共用场景背景、字体与配色。

encoding system utf-8

set ui_script_dir [file dirname [file normalize [info script]]]
source [file join $ui_script_dir ui_window_state.tcl]

set FONT "Noto Sans CJK SC"
if {[lsearch -exact [font families] $FONT] < 0} {
    if {[lsearch -exact [font families] "Unifont"] >= 0} {
        set FONT "Unifont"
    } else {
        set FONT "Sans"
    }
}
set MONO "DejaVu Sans Mono"
if {[lsearch -exact [font families] $MONO] < 0} {
    set MONO "Monospace"
}

set APP_NAME "Bash Minecraft Launcher"
set app_version [lindex $argv 0]
set mode [lindex $argv 1]
set dargs [lrange $argv 2 end]
set cancel_code 1
set hover_key ""
set btn_count 0
set ::list_active 0
array set ::list_photos {}
array set ::list_icon_files {}
array set ::list_col_x {}
array set ::list_col_w {}

# 完整页面保存位置作为后续窗口的锚点；紧凑对话框只继承，不覆盖锚点。
set ::save_window_on_exit 0
if {$mode eq "list" || $mode eq "buttons" || $mode eq "form" || $mode eq "text"} {
    set ::save_window_on_exit 1
}

set BG "#141b26"
set PANEL_BG "#0f1724"
set FG "#eef3fb"
set MUTED "#b8c6dd"
set ACCENT "#6ea8fe"

wm withdraw .
wm title . $APP_NAME
wm resizable . 0 0

proc ::try_photo {path} {
    if {![file exists $path]} { return "" }
    if {[catch {image create photo -file $path} img]} { return "" }
    return $img
}

proc ::result {text} {
    ::ui_emit_result $text
}

set script_dir [file dirname [file normalize [info script]]]
set asset_dir [file normalize [file join $script_dir .. assets ui]]
set app_icon [::try_photo [file join $asset_dir app_icon_40.png]]
if {$app_icon eq ""} { set app_icon [::try_photo [file join $asset_dir logo_40.png]] }

# 文件选择由 Tk 自己完成，不额外创建一套文件浏览器。
if {$mode eq "file"} {
    set dtitle [lindex $dargs 0]
    set start_dir [lindex $dargs 1]
    set path [tk_getOpenFile -title "$dtitle - $APP_NAME" \
        -initialdir $start_dir \
        -filetypes {{"Mod 文件 (*.jar)" "*.jar"} {"所有文件 (*)" "*"}}]
    if {$path eq ""} { exit 1 }
    puts $path
    flush stdout
    exit 0
}

set bg_image [::try_photo [file join $asset_dir background.png]]
set page_bg_image [::try_photo [file join $asset_dir background_page.png]]
if {$page_bg_image eq ""} { set page_bg_image $bg_image }
set row_normal [::try_photo [file join $asset_dir row_menu.png]]
set row_hover [::try_photo [file join $asset_dir row_menu_hover.png]]
set btn_primary [::try_photo [file join $asset_dir btn_primary.png]]
set btn_primary_hover [::try_photo [file join $asset_dir btn_primary_hover.png]]
set btn_secondary [::try_photo [file join $asset_dir btn_secondary.png]]
set btn_secondary_hover [::try_photo [file join $asset_dir btn_secondary_hover.png]]
set hover_item_photo [::try_photo [file join $asset_dir hover_item.png]]
set nav_item_photo [::try_photo [file join $asset_dir nav_item.png]]
set entry_well [::try_photo [file join $asset_dir entry_well.png]]

catch {ttk::style theme use clam}

proc ::new_window {} {
    set root [frame .root -bg $::BG -highlightthickness 0]
    pack $root -fill both -expand 1
    set content [frame $root.content -bg $::BG -highlightthickness 0]
    pack $content -fill both -expand 1
    wm protocol . WM_DELETE_WINDOW {::ui_cancel $::cancel_code}
    if {$::app_icon ne ""} { catch {wm iconphoto . $::app_icon} }
    return $root
}

proc ::show_window {width {focus_widget ""}} {
    update idletasks
    set h [winfo reqheight .root]
    set anchor [::initial_window_position $width $h]
    wm geometry . ${width}x${h}
    wm deiconify .
    raise .
    update idletasks
    if {[llength $anchor] == 2} {
        lassign $anchor x y
    } else {
        set sw [winfo screenwidth .]
        set sh [winfo screenheight .]
        set x [expr {($sw - $width) / 2}]
        set y [expr {($sh - $h) / 2}]
        if {$x < 0} { set x 0 }
        if {$y < 0} { set y 0 }
    }
    wm geometry . ${width}x${h}+${x}+${y}
    ::remember_window_offset $x $y
    after 100 [list ::remember_window_offset $x $y]
    if {$focus_widget ne ""} {
        focus -force $focus_widget
    } else {
        focus -force .
    }
    if {$::save_window_on_exit} {
        after 50 ::signal_window_ready
    }
}

proc ::button_hover {c img_tag image} {
    if {$img_tag ne "" && $image ne ""} {
        $c itemconfigure $img_tag -image $image
    }
}

proc ::button_enter {c img_tag image} {
    $c configure -cursor hand2
    ::button_hover $c $img_tag $image
}

proc ::button_leave {c img_tag image} {
    $c configure -cursor ""
    ::button_hover $c $img_tag $image
}

proc ::image_button {x y w h normal hover text bg command {fg "#ffffff"}} {
    incr ::btn_count
    set c .root.content.canvas
    set tag "uibtn$::btn_count"
    set img_tag "uibtnimg$::btn_count"
    if {$normal ne ""} {
        $c create image $x $y -anchor nw -image $normal -tags [list $tag $img_tag]
    }
    $c create text [expr {$x + $w / 2}] [expr {$y + $h / 2}] -anchor center -text $text \
        -fill $fg -font [list $::FONT 11] -tags [list $tag]
    $c bind $tag <Enter> [list ::button_enter $c $img_tag $hover]
    $c bind $tag <Leave> [list ::button_leave $c $img_tag $normal]
    $c bind $tag <Button-1> $command
    return $tag
}

proc ::dark_scrollbar {path command} {
    return [scrollbar $path -orient vertical -command $command \
        -bg "#33465f" -troughcolor "#0b131d" -activebackground "#4c6284" \
        -highlightthickness 0 -bd 0 -relief flat -width 14]
}

proc ::menu_row {y text} {
    incr ::btn_count
    set c $::page_c
    set tag "uibtn$::btn_count"
    set img_tag "uibtnimg$::btn_count"
    if {$::row_normal ne ""} {
        $c create image 316 $y -anchor nw -image $::row_normal -tags [list $tag $img_tag]
    }
    $c create text 340 [expr {$y + 32}] -anchor w -text $text -fill $::FG \
        -font [list $::FONT 12] -tags [list $tag]
    $c create text 1004 [expr {$y + 32}] -anchor e -text "›" -fill $::MUTED \
        -font [list $::FONT 18] -tags [list $tag]
    if {$::row_normal ne "" && $::row_hover ne ""} {
        $c bind $tag <Enter> [list ::button_enter $c $img_tag $::row_hover]
        $c bind $tag <Leave> [list ::button_leave $c $img_tag $::row_normal]
    }
    $c bind $tag <Button-1> [list ::result $text]
    return $tag
}

proc ::page_canvas {} {
    set c [canvas .root.content.canvas -width 1080 -height 606 -bg $::BG \
        -highlightthickness 0 -bd 0]
    pack $c -fill both -expand 1
    if {$::page_bg_image ne ""} { $c create image 0 0 -anchor nw -image $::page_bg_image }
    return $c
}

proc ::ellipsize {text width font} {
    if {$width <= 0} { return "" }
    if {[font measure $font $text] <= $width} { return $text }
    set ell "…"
    if {[font measure $font $ell] > $width} { return "" }
    set lo 0
    set hi [string length $text]
    while {$lo < $hi} {
        set mid [expr {($lo + $hi + 1) / 2}]
        set candidate "[string range $text 0 [expr {$mid - 1}]]$ell"
        if {[font measure $font $candidate] <= $width} {
            set lo $mid
        } else {
            set hi [expr {$mid - 1}]
        }
    }
    if {$lo <= 0} { return $ell }
    return "[string range $text 0 [expr {$lo - 1}]]$ell"
}

proc ::list_photo {path} {
    if {[info exists ::list_photos($path)]} { return $::list_photos($path) }
    set img ""
    if {[file exists $path]} {
        if {![catch {image create photo -file $path} ph]} { set img $ph }
    }
    set ::list_photos($path) $img
    return $img
}

proc ::list_row_bg {idx} {
    if {$idx == $::list_selected || $idx == $::list_hover} {
        if {$::row_hover ne ""} { return $::row_hover }
    }
    return $::row_normal
}

proc ::list_update_bgs {} {
    set total [llength $::list_rows]
    for {set i $::list_offset} {$i < $total && $i < $::list_offset + $::list_visible} {incr i} {
        set bg [::list_row_bg $i]
        if {$bg ne ""} { catch {$::page_c itemconfigure rowbg$i -image $bg} }
    }
}

proc ::list_scrollbar_update {} {
    if {![info exists ::list_sb] || $::list_sb eq ""} { return }
    set total [llength $::list_rows]
    if {$total <= $::list_visible} {
        catch {$::list_sb set 0.0 1.0}
    } else {
        catch {$::list_sb set [expr {double($::list_offset) / $total}] \
            [expr {double($::list_offset + $::list_visible) / $total}]}
    }
}

proc ::list_render {} {
    set c $::page_c
    $c delete listrow
    set total [llength $::list_rows]
    set end [expr {$::list_offset + $::list_visible - 1}]
    if {$end >= $total} { set end [expr {$total - 1}] }
    if {$end >= $::list_offset} {
        set font [list $::FONT 10]
        for {set i $::list_offset} {$i <= $end} {incr i} {
            set y [expr {$::list_row_y + ($i - $::list_offset) * $::list_pitch}]
            set cells [split [lindex $::list_rows $i] "\t"]
            set first [lindex $cells 0]
            set bg [::list_row_bg $i]
            if {$bg ne ""} {
                $c create image $::list_x $y -anchor nw -image $bg -tags [list listrow rowbg$i]
            } else {
                $c create rectangle $::list_x $y [expr {$::list_x + $::list_w}] \
                    [expr {$y + $::list_row_h}] -fill $::PANEL_BG -outline "" \
                    -tags [list listrow rowbg$i]
            }
            set img ""
            if {[info exists ::list_icon_files($first)]} {
                set img [::list_photo $::list_icon_files($first)]
            }
            if {$img ne ""} {
                $c create image [expr {$::list_x + 18}] [expr {$y + 16}] -anchor nw \
                    -image $img -tags [list listrow]
            }
            set first_x [expr {$::list_x + ($::list_has_icons ? 64 : 24)}]
            set first_w [expr {$::list_col_w(0) - ($::list_has_icons ? 64 : 24) - 8}]
            $c create text $first_x [expr {$y + 32}] -anchor w \
                -text [::ellipsize $first $first_w $font] -fill $::FG -font $font \
                -tags [list listrow]
            for {set col 1} {$col < $::list_ncols} {incr col} {
                set text [lindex $cells $col]
                if {$text eq ""} { set text "-" }
                set maxw [expr {$::list_col_w($col) - 8}]
                $c create text $::list_col_x($col) [expr {$y + 32}] -anchor w \
                    -text [::ellipsize $text $maxw $font] -fill $::FG -font $font \
                    -tags [list listrow]
            }
        }
    }
    ::list_scrollbar_update
}

proc ::list_scroll {args} {
    if {![info exists ::list_rows]} { return }
    set total [llength $::list_rows]
    if {$total <= 0} { return }
    set maxoff [expr {$total - $::list_visible}]
    if {$maxoff < 0} { set maxoff 0 }
    set off $::list_offset
    switch -- [lindex $args 0] {
        moveto {
            set off [expr {int([lindex $args 1] * $total + 0.5)}]
        }
        scroll {
            set amount [expr {int([lindex $args 1])}]
            if {[lindex $args 2] eq "pages"} {
                set amount [expr {$amount * $::list_visible}]
            }
            set off [expr {$::list_offset + $amount}]
        }
    }
    if {$off < 0} { set off 0 }
    if {$off > $maxoff} { set off $maxoff }
    if {$off == $::list_offset} {
        ::list_scrollbar_update
        return
    }
    set ::list_offset $off
    ::list_render
}

proc ::list_motion {x y} {
    set idx -1
    if {$x >= $::list_x && $x < $::list_x + $::list_w &&
        $y >= $::list_row_y && $y < $::list_row_y + $::list_visible * $::list_pitch} {
        set idx [expr {$::list_offset + int(($y - $::list_row_y) / $::list_pitch)}]
        if {$idx >= [llength $::list_rows]} { set idx -1 }
    }
    if {$idx != $::list_hover} {
        set ::list_hover $idx
        ::list_update_bgs
    }
    if {$idx >= 0} {
        $::page_c configure -cursor hand2
    } elseif {!($x >= 14 && $x <= 256 && $y >= 20 && $y <= 70)} {
        $::page_c configure -cursor ""
    }
}

proc ::list_click {x y} {
    if {$x < $::list_x || $x >= $::list_x + $::list_w} { return }
    if {$y < $::list_row_y || $y >= $::list_row_y + $::list_visible * $::list_pitch} { return }
    set idx [expr {$::list_offset + int(($y - $::list_row_y) / $::list_pitch)}]
    if {$idx >= [llength $::list_rows]} { return }
    set ::list_selected $idx
    set ::list_hover $idx
    ::list_update_bgs
}

proc ::list_activate {} {
    if {$::list_selected < 0 || $::list_selected >= [llength $::list_rows]} { return }
    set row [lindex $::list_rows $::list_selected]
    ::result [lindex [split $row "\t"] 0]
}

proc ::list_double {x y} {
    ::list_click $x $y
    ::list_activate
}

proc ::list_move {delta} {
    set total [llength $::list_rows]
    if {$total <= 0} { return }
    if {$::list_selected < 0} {
        set sel 0
    } else {
        set sel [expr {$::list_selected + $delta}]
    }
    if {$sel < 0} { set sel 0 }
    if {$sel >= $total} { set sel [expr {$total - 1}] }
    set ::list_selected $sel
    set ::list_hover $sel
    if {$sel < $::list_offset} { set ::list_offset $sel }
    if {$sel >= $::list_offset + $::list_visible} {
        set ::list_offset [expr {$sel - $::list_visible + 1}]
    }
    set maxoff [expr {$total - $::list_visible}]
    if {$maxoff < 0} { set maxoff 0 }
    if {$::list_offset < 0} { set ::list_offset 0 }
    if {$::list_offset > $maxoff} { set ::list_offset $maxoff }
    ::list_render
}

proc ::list_wheel {delta x y} {
    if {$x >= $::list_x && $x < $::list_x + $::list_w} {
        ::list_scroll scroll [expr {$delta * 3}] units
    }
}

proc ::page_motion {x y} {
    if {$x >= 14 && $x <= 256 && $y >= 20 && $y <= 70} {
        if {$::back_normal ne ""} { $::page_c itemconfigure $::back_normal -state hidden }
        if {$::back_hover ne ""} { $::page_c itemconfigure $::back_hover -state normal }
        $::page_c configure -cursor hand2
    } else {
        if {$::back_normal ne ""} { $::page_c itemconfigure $::back_normal -state normal }
        if {$::back_hover ne ""} { $::page_c itemconfigure $::back_hover -state hidden }
        $::page_c configure -cursor ""
    }
    if {$::list_active} { ::list_motion $x $y }
}

proc ::page_click {x y} {
    if {$x >= 14 && $x <= 256 && $y >= 20 && $y <= 70} {
        ::ui_cancel $::cancel_code
        return
    }
    if {$::list_active} { ::list_click $x $y }
}

proc ::page_sidebar {title prompt} {
    set ::page_c .root.content.canvas
    set ::back_normal ""
    set ::back_hover ""
    if {$::nav_item_photo ne ""} {
        set ::back_normal [$::page_c create image 14 20 -anchor nw -image $::nav_item_photo]
    }
    if {$::hover_item_photo ne ""} {
        set ::back_hover [$::page_c create image 14 20 -anchor nw -image $::hover_item_photo -state hidden]
    }
    $::page_c create text 26 45 -anchor w -text "← 返回" -fill $::FG -font [list $::FONT 11 bold]
    $::page_c create text 24 88 -anchor nw -text $title -fill $::FG -font [list $::FONT 15 bold] -width 222
    $::page_c create text 24 140 -anchor nw -text $prompt -fill $::MUTED -font [list $::FONT 9] -width 222
    if {$::app_version ne ""} {
        $::page_c create text 24 586 -anchor sw -text "v$::app_version" -fill "#c6d0e8" -font [list $::FONT 9]
    }
    bind $::page_c <Motion> {::page_motion %x %y}
    bind $::page_c <Leave> {::page_motion -1 -1}
    bind $::page_c <Button-1> {::page_click %x %y}
}

proc ::setup_page {title prompt} {
    ::new_window
    wm title . "$title - $::APP_NAME"
    ::page_canvas
    ::page_sidebar $title $prompt
}

proc ::entry_field {x y width value} {
    set entry [entry .root.content.entry$::btn_count -font [list $::FONT 11] \
        -bg "#152032" -fg $::FG -insertbackground $::ACCENT \
        -relief flat -bd 0 -highlightthickness 0 -selectbackground "#3c5a8a" \
        -selectforeground "#ffffff"]
    incr ::btn_count
    place $entry -x [expr {$x + 8}] -y [expr {$y + 6}] -width [expr {$width - 16}] -height 24
    $entry insert 0 $value
    return $entry
}

# 首先根据模式确定取消返回码。
if {$mode eq "info" || $mode eq "error" || $mode eq "text"} {
    set cancel_code 0
}

# ---------------------------------------------------------------------------
# 列表页面
# ---------------------------------------------------------------------------
if {$mode eq "list"} {
    set dtitle [lindex $dargs 0]
    set prompt [lindex $dargs 1]
    set icon_map [lindex $dargs 2]
    set headers [lrange $dargs 3 end]
    set rows {}
    while {[gets stdin line] >= 0} {
        if {$line ne ""} { lappend rows $line }
    }
    ::setup_page $dtitle $prompt

    # 图标映射
    array set icon_files {}
    if {$icon_map ne "" && $icon_map ne "-" && [file exists $icon_map]} {
        set f [open $icon_map r]
        while {[gets $f line] >= 0} {
            set cells [split $line "\t"]
            if {[llength $cells] >= 2 && [lindex $cells 0] ne ""} {
                set icon_files([lindex $cells 0]) [lindex $cells 1]
            }
        }
        close $f
    }
    array unset ::list_icon_files
    array set ::list_icon_files [array get icon_files]
    set ::list_has_icons 0
    foreach row $rows {
        set first [lindex [split $row "\t"] 0]
        if {[info exists icon_files($first)] && $icon_files($first) ne ""} {
            set ::list_has_icons 1
            break
        }
    }

    set ncols [llength $headers]
    if {$ncols < 1} { set ncols 1; set headers [list "操作"] }
    # 根据内容粗略分配列宽
    array set weights {}
    for {set i 0} {$i < $ncols} {incr i} { set weights($i) [string length [lindex $headers $i]] }
    foreach row $rows {
        set cells [split $row "\t"]
        for {set i 0} {$i < $ncols} {incr i} {
            set l [string length [lindex $cells $i]]
            if {$l > $weights($i)} { set weights($i) $l }
        }
    }
    set sum 0
    for {set i 0} {$i < $ncols} {incr i} {
        set w $weights($i)
        if {$w < 4} { set w 4 }
        if {$w > 34} { set w 34 }
        set weights($i) $w
        set sum [expr {$sum + $w}]
    }
    set firstw [expr {int(700.0 * $weights(0) / $sum)}]
    if {$firstw < 180 && $ncols > 1} { set firstw 180 }
    set rest [expr {700 - $firstw}]
    set other_sum 0
    for {set i 1} {$i < $ncols} {incr i} { set other_sum [expr {$other_sum + $weights($i)}] }
    if {$other_sum < 1} { set other_sum 1 }

    set ::list_x 316
    set ::list_w 714
    set ::list_row_y 72
    set ::list_row_h 64
    set ::list_pitch 68
    set ::list_visible 7
    set ::list_offset 0
    set ::list_selected -1
    set ::list_hover -1
    set ::list_ncols $ncols
    set ::list_rows $rows
    set ::list_col_w(0) $firstw
    set ::list_col_x(0) [expr {$::list_x + 24}]
    set pos [expr {$::list_x + $firstw}]
    for {set i 1} {$i < $ncols} {incr i} {
        set w [expr {int(double($rest) * $weights($i) / $other_sum)}]
        if {$w < 70} { set w 70 }
        set ::list_col_w($i) $w
        set ::list_col_x($i) $pos
        set pos [expr {$pos + $w}]
    }

    # 表头
    set header_y 44
    set header_font [list $::FONT 9 bold]
    $::page_c create text $::list_col_x(0) $header_y -anchor w -text [lindex $headers 0] \
        -fill "#c6d3eb" -font $header_font -tags {listhead}
    for {set i 1} {$i < $ncols} {incr i} {
        $::page_c create text $::list_col_x($i) $header_y -anchor w -text [lindex $headers $i] \
            -fill "#c6d3eb" -font $header_font -tags {listhead}
    }
    $::page_c create line [expr {$::list_x + 24}] 62 [expr {$::list_x + $::list_w - 24}] 62 \
        -fill "#3d4e67" -width 1 -tags {listhead}

    set ::list_sb [::dark_scrollbar .root.content.sb [list ::list_scroll]]
    place $::list_sb -x 1034 -y 68 -width 14 -height 486
    set ::list_active 1
    ::list_render

    $::page_c create text 316 562 -anchor w -text "双击条目直接打开 · Enter 打开选中项" \
        -fill "#8fa1bd" -font [list $::FONT 9]
    bind $::page_c <Double-1> {::list_double %x %y}
    bind $::page_c <Return> {::list_activate}
    bind $::page_c <KP_Enter> {::list_activate}
    bind $::page_c <Up> {::list_move -1}
    bind $::page_c <Down> {::list_move 1}
    bind $::page_c <Button-4> {::list_wheel -1 %x %y}
    bind $::page_c <Button-5> {::list_wheel 1 %x %y}
    bind . <Escape> {::ui_cancel 1}
    ::show_window 1080 $::page_c
    vwait forever
}

# ---------------------------------------------------------------------------
# 操作按钮页面
# ---------------------------------------------------------------------------
if {$mode eq "buttons"} {
    set dtitle [lindex $dargs 0]
    set prompt [lindex $dargs 1]
    set labels [lrange $dargs 2 end]
    ::setup_page $dtitle $prompt
    set y 46
    foreach label $labels {
        ::menu_row $y $label
        incr y 76
    }
    $::page_c create text 316 566 -anchor w -text "单击条目直接打开" -fill "#8fa1bd" -font [list $::FONT 9]
    bind . <Escape> {::ui_cancel 1}
    ::show_window 1080
    vwait forever
}

# ---------------------------------------------------------------------------
# 表单页面
# ---------------------------------------------------------------------------
if {$mode eq "form"} {
    set dtitle [lindex $dargs 0]
    set prompt [lindex $dargs 1]
    set ok_label [lindex $dargs 2]
    set cancel_label [lindex $dargs 3]
    set fields [lrange $dargs 4 end]
    ::setup_page $dtitle $prompt
    set entries {}
    set count [expr {[llength $fields] / 2}]
    for {set i 0} {$i < $count} {incr i} {
        set label [lindex $fields [expr {$i * 2}]]
        set value [lindex $fields [expr {$i * 2 + 1}]]
        set y [expr {54 + $i * 72}]
        $::page_c create text 340 $y -anchor nw -text $label -fill $::MUTED -font [list $::FONT 9]
        if {$::entry_well ne ""} {
            $::page_c create image 340 [expr {$y + 21}] -anchor nw -image $::entry_well
        }
        set e [::entry_field 340 [expr {$y + 21}] 604 $value]
        lappend entries $e
    }
    set first_entry ""
    if {[llength $entries] > 0} { set first_entry [lindex $entries 0] }
    # entries 通过全局数组供按钮和回车回调访问。
    set ::form_entries $entries
    set ::form_save {
        set vals {}
        foreach e $::form_entries { lappend vals [$e get] }
        ::result [join $vals "\x1f"]
    }
    foreach e $entries {
        bind $e <Return> $::form_save
        bind $e <KP_Enter> $::form_save
    }
    ::image_button 708 520 152 44 $::btn_secondary $::btn_secondary_hover $cancel_label $::PANEL_BG {::ui_cancel 1} "#e6eefb"
    ::image_button 872 520 152 44 $::btn_primary $::btn_primary_hover $ok_label $::PANEL_BG $::form_save "#ffffff"
    bind . <Escape> {::ui_cancel 1}
    ::show_window 1080 $first_entry
    vwait forever
}

# ---------------------------------------------------------------------------
# 只读文本页面
# ---------------------------------------------------------------------------
if {$mode eq "text"} {
    set dtitle [lindex $dargs 0]
    set file_path [lindex $dargs 1]
    set prompt "只读日志"
    if {$file_path ne ""} { append prompt "\n$file_path" }
    ::setup_page $dtitle $prompt
    set txt [text .root.content.txt -wrap word -bg "#0b131d" -fg "#dbe7fb" \
        -insertbackground $::ACCENT -relief flat -bd 0 -highlightthickness 0 \
        -font [list $::MONO 10] -selectbackground "#3c5a8a"]
    place $txt -x 316 -y 46 -width 700 -height 490
    if {$file_path ne "" && [file exists $file_path]} {
        set f [open $file_path r]
        set content [read $f]
        close $f
    } else {
        set content "（文件不存在：$file_path）"
    }
    $txt insert 1.0 $content
    $txt configure -state disabled
    set sb [::dark_scrollbar .root.content.sb [list $txt yview]]
    place $sb -x 1018 -y 46 -width 14 -height 490
    $txt configure -yscrollcommand [list $sb set]
    bind . <Escape> {::ui_cancel 0}
    ::show_window 1080
    vwait forever
}

# ---------------------------------------------------------------------------
# 紧凑消息框
# ---------------------------------------------------------------------------
if {$mode eq "info" || $mode eq "error" || $mode eq "yesno"} {
    set dtitle [lindex $dargs 0]
    set message [lindex $dargs 1]
    if {$mode eq "yesno"} { set cancel_code 1 } else { set cancel_code 0 }
    ::new_window
    wm title . "$dtitle - $::APP_NAME"
    set W 700
    set H 400
    set c [canvas .root.content.canvas -width $W -height $H -bg $::BG -highlightthickness 0 -bd 0]
    pack $c -fill both -expand 1
    set accent $::ACCENT
    if {$mode eq "error"} { set accent "#d64545" } elseif {$mode eq "yesno"} { set accent "#e3b45a" }
    $c create rectangle 28 30 32 52 -fill $accent -outline ""
    $c create text 44 30 -anchor nw -text $dtitle -fill $::FG -font [list $::FONT 13 bold] -width 628
    set use_text [expr {[string length $message] > 620 || [llength [split $message "\n"]] > 6}]
    if {$use_text} {
        set txt [text .root.content.msg -wrap word -bg "#0b131d" -fg $::FG \
            -insertbackground $::ACCENT -relief flat -bd 0 -highlightthickness 0 \
            -font [list $::FONT 10]]
        $txt insert 1.0 $message
        $txt configure -state disabled
        place $txt -x 28 -y 78 -width 628 -height 232
        set sb [::dark_scrollbar .root.content.msg.sb [list $txt yview]]
        place $sb -x 660 -y 78 -width 14 -height 232
        $txt configure -yscrollcommand [list $sb set]
    } else {
        $c create text 28 78 -anchor nw -text $message -fill $::FG -font [list $::FONT 10] -width 644
    }
    if {$mode eq "yesno"} {
        ::image_button 356 332 152 44 $::btn_secondary $::btn_secondary_hover "取消" $::BG {::ui_cancel 1} "#e6eefb"
        ::image_button 520 332 152 44 $::btn_primary $::btn_primary_hover "确定" $::BG {exit 0} "#ffffff"
    } else {
        ::image_button 520 332 152 44 $::btn_primary $::btn_primary_hover "确定" $::BG {exit 0} "#ffffff"
    }
    bind . <Escape> {::ui_cancel $::cancel_code}
    ::show_window $W
    vwait forever
}

# ---------------------------------------------------------------------------
# 单行输入框
# ---------------------------------------------------------------------------
if {$mode eq "input"} {
    set dtitle [lindex $dargs 0]
    set prompt [lindex $dargs 1]
    set default [lindex $dargs 2]
    ::new_window
    wm title . "$dtitle - $::APP_NAME"
    set W 660
    set H 300
    set c [canvas .root.content.canvas -width $W -height $H -bg $::BG -highlightthickness 0 -bd 0]
    pack $c -fill both -expand 1
    $c create rectangle 28 30 32 52 -fill $::ACCENT -outline ""
    $c create text 44 30 -anchor nw -text $dtitle -fill $::FG -font [list $::FONT 13 bold] -width 588
    $c create text 28 78 -anchor nw -text $prompt -fill $::FG -font [list $::FONT 10] -width 604
    if {$::entry_well ne ""} {
        $c create image 28 156 -anchor nw -image $::entry_well
    }
    set e [entry .root.content.entry -font [list $::FONT 11] -bg "#152032" -fg $::FG \
        -insertbackground $::ACCENT -relief flat -bd 0 -highlightthickness 0 \
        -selectbackground "#3c5a8a" -selectforeground "#ffffff"]
    place $e -x 36 -y 162 -width 588 -height 24
    $e insert 0 $default
    set submit {
        ::result [$::input_entry get]
    }
    set ::input_entry $e
    bind $e <Return> $submit
    bind $e <KP_Enter> $submit
    ::image_button 316 232 152 44 $::btn_secondary $::btn_secondary_hover "取消" $::BG {::ui_cancel 1} "#e6eefb"
    ::image_button 480 232 152 44 $::btn_primary $::btn_primary_hover "确定" $::BG $submit "#ffffff"
    bind . <Escape> {::ui_cancel 1}
    ::show_window $W $e
    vwait forever
}

# ---------------------------------------------------------------------------
# 进度窗口
# ---------------------------------------------------------------------------
if {$mode eq "progress"} {
    set dtitle [lindex $dargs 0]
    set cancel_code 0
    ::new_window
    wm title . "$dtitle - $::APP_NAME"
    set W 620
    set H 200
    set c [canvas .root.content.canvas -width $W -height $H -bg $::BG -highlightthickness 0 -bd 0]
    pack $c -fill both -expand 1
    $c create rectangle 28 30 32 52 -fill $::ACCENT -outline ""
    set ::pheading [$c create text 44 30 -anchor nw -text $dtitle -fill $::FG -font [list $::FONT 13 bold] -width 548]
    set ::pstatus [$c create text 28 78 -anchor nw -text "准备中..." -fill $::MUTED -font [list $::FONT 10] -width 564]
    catch {ttk::style configure BML.Horizontal.TProgressbar -troughcolor "#0b131d" -background $::ACCENT \
        -bordercolor "#0b131d" -lightcolor "#7ab6ff" -darkcolor "#5c8ad0" -thickness 18}
    set ::pbar [ttk::progressbar .root.content.pb -style BML.Horizontal.TProgressbar \
        -mode determinate -maximum 100 -variable ::pvalue]
    set ::pvalue 0
    place $::pbar -x 28 -y 132 -width 564 -height 18
    set ::ppct [$c create text 28 162 -anchor w -text "0%" -fill $::MUTED -font [list $::FONT 9]]
    set ::pdone 0
    proc ::progress_read {} {
        while {[gets stdin line] >= 0} {
            if {$line eq ""} continue
            if {[string index $line 0] eq "#"} {
                set msg [string trimleft [string range $line 1 end] " "]
                $::page_c itemconfigure $::pstatus -text $msg
            } elseif {[string is integer -strict $line]} {
                set ::pvalue $line
                catch {::.root.content.canvas itemconfigure $::ppct -text "${line}%"}
            }
        }
        if {[eof stdin]} {
            catch {fileevent stdin readable {}}
            if {!$::pdone} {
                set ::pdone 1
                after 180 {exit 0}
            }
        }
    }
    # parent page canvas used by progress_read
    set ::page_c $c
    fconfigure stdin -blocking 0 -buffering line
    fileevent stdin readable ::progress_read
    bind . <Escape> { }
    ::show_window $W
    vwait forever
}

exit 0
