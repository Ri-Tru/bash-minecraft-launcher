#!/usr/bin/env wish
# 二级页面 / 对话框（本地 Tcl/Tk 运行时）。
# 与主窗口共用标题栏、场景背景、字体与配色。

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

# 完整页面保存位置作为后续窗口的锚点；紧凑对话框只继承，不覆盖锚点。
set ::save_window_on_exit 0
if {$mode eq "list" || $mode eq "buttons" || $mode eq "form" || $mode eq "text"} {
    set ::save_window_on_exit 1
}

set TITLE_BG "#5b6ac7"
set TITLE_BORDER "#4553a6"
set BG "#141b26"
set PANEL_BG "#0f1724"
set FG "#eef3fb"
set MUTED "#b8c6dd"
set ACCENT "#6ea8fe"
set CLOSE_HOVER "#d64545"

wm withdraw .
wm overrideredirect . 1
wm title . $APP_NAME
wm resizable . 0 0

proc ::try_photo {path} {
    if {![file exists $path]} { return "" }
    if {[catch {image create photo -file $path} img]} { return "" }
    return $img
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
set panel_image [::try_photo [file join $asset_dir page_panel.png]]
set row_normal [::try_photo [file join $asset_dir row_menu.png]]
set row_hover [::try_photo [file join $asset_dir row_menu_hover.png]]
set btn_primary [::try_photo [file join $asset_dir btn_primary.png]]
set btn_primary_hover [::try_photo [file join $asset_dir btn_primary_hover.png]]
set btn_secondary [::try_photo [file join $asset_dir btn_secondary.png]]
set btn_secondary_hover [::try_photo [file join $asset_dir btn_secondary_hover.png]]
set hover_item_photo [::try_photo [file join $asset_dir hover_item.png]]
set entry_well [::try_photo [file join $asset_dir entry_well.png]]

catch {ttk::style theme use clam}

proc ::new_window {show_close} {
    set root [frame .root -bg $::BG -highlightthickness 0]
    pack $root -fill both -expand 1
    set titlebar [frame $root.titlebar -bg $::TITLE_BG -height 54]
    pack $titlebar -fill x -side top
    set logoLabel ""
    if {$::app_icon ne ""} {
        set logoLabel [label $titlebar.logo -image $::app_icon -bg $::TITLE_BG -bd 0 -highlightthickness 0]
        pack $logoLabel -side left -padx {14 9} -pady 0
    }
    set titleLabel [label $titlebar.title -text $::APP_NAME \
        -bg $::TITLE_BG -fg "#ffffff" -font [list $::FONT 12 bold] -anchor w]
    pack $titleLabel -side left -fill y
    if {$::app_version ne ""} {
        set versionLabel [label $titlebar.version -text $::app_version \
            -bg $::TITLE_BG -fg "#dce3ff" -font [list $::FONT 9] -anchor w]
        pack $versionLabel -side left -fill y -padx {8 0}
    }
    if {$show_close} {
        set closeBtn [button $titlebar.close -text "✕" -command {::ui_cancel $::cancel_code} \
            -bg $::TITLE_BG -fg "#ffffff" -activebackground $::CLOSE_HOVER -activeforeground "#ffffff" \
            -relief flat -bd 0 -highlightthickness 0 -cursor hand2 \
            -font [list $::FONT 13 bold] -width 3 -takefocus 0]
        pack $closeBtn -side right -fill y
    }
    frame $root.titleline -bg $::TITLE_BORDER -height 1
    pack $root.titleline -fill x -side top
    foreach w [list $titlebar $titleLabel] {
        bind $w <ButtonPress-1> {::start_move %X %Y}
        bind $w <B1-Motion> {::drag_move %X %Y}
    }
    if {$logoLabel ne ""} {
        bind $logoLabel <ButtonPress-1> {::start_move %X %Y}
        bind $logoLabel <B1-Motion> {::drag_move %X %Y}
    }
    if {$::app_version ne ""} {
        bind $versionLabel <ButtonPress-1> {::start_move %X %Y}
        bind $versionLabel <B1-Motion> {::drag_move %X %Y}
    }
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
    grab set .
    if {$focus_widget ne ""} {
        focus -force $focus_widget
    } else {
        focus -force .
    }
    if {$::save_window_on_exit} {
        after 50 ::signal_window_ready
    }
}

proc ::image_button {x y w h normal hover text bg command {fg "#ffffff"}} {
    incr ::btn_count
    set c [canvas .root.content.btn$::btn_count -width $w -height $h -bg $bg \
        -highlightthickness 0 -bd 0 -cursor hand2]
    place $c -x $x -y $y
    if {$normal ne ""} { $c create image 0 0 -anchor nw -image $normal }
    $c create text [expr {$w / 2}] [expr {$h / 2}] -anchor center -text $text \
        -fill $fg -font [list $::FONT 11]
    if {$normal ne "" && $hover ne ""} {
        bind $c <Enter> [list $c itemconfigure 1 -image $hover]
        bind $c <Leave> [list $c itemconfigure 1 -image $normal]
    }
    bind $c <Button-1> $command
    return $c
}

proc ::dark_scrollbar {path command} {
    return [scrollbar $path -orient vertical -command $command \
        -bg "#33465f" -troughcolor "#0b131d" -activebackground "#4c6284" \
        -highlightthickness 0 -bd 0 -relief flat -width 14]
}

proc ::menu_row {y text} {
    incr ::btn_count
    set c [canvas .root.content.row$::btn_count -width 714 -height 64 -bg $::PANEL_BG \
        -highlightthickness 0 -bd 0 -cursor hand2]
    place $c -x 316 -y $y
    if {$::row_normal ne ""} { $c create image 0 0 -anchor nw -image $::row_normal }
    $c create text 24 32 -anchor w -text $text -fill $::FG -font [list $::FONT 12]
    $c create text 688 32 -anchor e -text "›" -fill $::MUTED -font [list $::FONT 18]
    if {$::row_normal ne "" && $::row_hover ne ""} {
        bind $c <Enter> [list $c itemconfigure 1 -image $::row_hover]
        bind $c <Leave> [list $c itemconfigure 1 -image $::row_normal]
    }
    bind $c <Button-1> [list ::result $text]
    return $c
}

proc ::page_canvas {} {
    set c [canvas .root.content.canvas -width 1080 -height 606 -bg $::BG \
        -highlightthickness 0 -bd 0]
    pack $c -fill both -expand 1
    if {$::bg_image ne ""} { $c create image 0 0 -anchor nw -image $::bg_image }
    if {$::panel_image ne ""} { $c create image 292 22 -anchor nw -image $::panel_image }
    return $c
}

proc ::page_motion {x y} {
    if {$x >= 14 && $x <= 256 && $y >= 20 && $y <= 70} {
        if {$::back_hover ne ""} { $::page_c itemconfigure $::back_hover -state normal }
        $::page_c configure -cursor hand2
    } else {
        if {$::back_hover ne ""} { $::page_c itemconfigure $::back_hover -state hidden }
        $::page_c configure -cursor ""
    }
}

proc ::page_click {x y} {
    if {$x >= 14 && $x <= 256 && $y >= 20 && $y <= 70} {
        ::ui_cancel $::cancel_code
    }
}

proc ::page_sidebar {title prompt} {
    set ::page_c .root.content.canvas
    set ::back_hover ""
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
    ::new_window 1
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
    set ncols [llength $headers]
    if {$ncols < 1} { set ncols 1; set headers [list "操作"] }
    set cols {}
    for {set i 1} {$i < $ncols} {incr i} { lappend cols "c$i" }
    catch {ttk::style configure BML.Treeview -background $::PANEL_BG -fieldbackground $::PANEL_BG \
        -foreground $::FG -rowheight 44 -font [list $::FONT 10] -borderwidth 0 -relief flat \
        -bordercolor $::PANEL_BG -lightcolor $::PANEL_BG -darkcolor $::PANEL_BG}
    catch {ttk::style map BML.Treeview -background [list selected "#334b74"] -foreground [list selected "#ffffff"]}
    foreach sname {BML.Treeview.Heading Treeview.Heading} {
        catch {ttk::style configure $sname -background "#172437" -foreground "#c6d3eb" \
            -relief flat -font [list $::FONT 9 bold] -padding {8 6}}
        catch {ttk::style map $sname -background [list active "#1e2f47"]}
    }
    set tv [ttk::treeview .root.content.tv -style BML.Treeview -show {tree headings} \
        -columns $cols -height 10]
    place $tv -x 316 -y 46 -width 700 -height 490
    if {$ncols > 0} {
        $tv heading #0 -text [lindex $headers 0] -anchor w
    }
    for {set i 1} {$i < $ncols} {incr i} {
        $tv heading c$i -text [lindex $headers $i] -anchor w
    }
    # 根据内容粗略分配列宽
    array set weights {}
    for {set i 0} {$i < $ncols} {incr i} { set weights($i) [string length [lindex $headers $i]] }
    foreach row $rows {
        set cells [split $row "\t"]
        for {set i 0} {$i < $ncols} {incr i} {
            set s [lindex $cells $i]
            set l [string length $s]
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
    # 首列占比稍高
    set firstw [expr {int(700.0 * $weights(0) / $sum)}]
    if {$firstw < 180 && $ncols > 1} { set firstw 180 }
    $tv column #0 -width $firstw -stretch 0 -anchor w
    set rest [expr {700 - $firstw}]
    set other_sum 0
    for {set i 1} {$i < $ncols} {incr i} { set other_sum [expr {$other_sum + $weights($i)}] }
    if {$other_sum < 1} { set other_sum 1 }
    for {set i 1} {$i < $ncols} {incr i} {
        set w [expr {int(double($rest) * $weights($i) / $other_sum)}]
        if {$w < 70} { set w 70 }
        $tv column c$i -width $w -stretch 1 -anchor w
    }
    # 图标和行
    array set photos {}
    foreach row $rows {
        set cells [split $row "\t"]
        set first [lindex $cells 0]
        set img ""
        if {[info exists icon_files($first)] && $icon_files($first) ne ""} {
            set p $icon_files($first)
            if {![info exists photos($p)]} {
                set photos($p) ""
                if {[file exists $p]} {
                    if {![catch {image create photo -file $p} ph]} { set photos($p) $ph }
                }
            }
            set img $photos($p)
        }
        set vals [lrange $cells 1 end]
        $tv insert "" end -text $first -image $img -values $vals
    }
    set sb [::dark_scrollbar .root.content.sb [list $tv yview]]
    place $sb -x 1018 -y 46 -width 14 -height 490
    $tv configure -yscrollcommand [list $sb set]
    $::page_c create text 316 562 -anchor w -text "双击条目直接打开 · Enter 打开选中项" \
        -fill "#8fa1bd" -font [list $::FONT 9]
    bind $tv <Double-1> {
        set item [%W identify row %x %y]
        if {$item ne ""} { ::result [%W item $item -text] }
    }
    bind $tv <Return> {
        set item [%W focus]
        if {$item ne ""} { ::result [%W item $item -text] }
    }
    bind . <Escape> {::ui_cancel 1}
    ::show_window 1080 $tv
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
    ::new_window 1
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
    ::new_window 1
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
    ::new_window 0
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
