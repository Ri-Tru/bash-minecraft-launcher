# 直接在 Tk 画布上绘制圆角控件，不依赖按钮图片资源。

proc ::ui_button_colors {variant state} {
    switch -- $variant {
        primary {
            if {$state eq "hover"} { return [list "#6d7ee5" "#abb6ff"] }
            return [list "#5f70d9" "#9aa7f2"]
        }
        tile {
            if {$state eq "hover"} { return [list "#8b99f0" "#bdc6ff"] }
            return [list "#7d8be9" "#aab4ff"]
        }
        default {
            if {$state eq "hover"} { return [list "#303b48" "#6c7d9a"] }
            return [list "#232b34" "#4b586b"]
        }
    }
}

proc ::ui_round_points {x y w h r {n 12}} {
    if {$r > double($w) / 2.0} { set r [expr {double($w) / 2.0}] }
    if {$r > double($h) / 2.0} { set r [expr {double($h) / 2.0}] }
    set pi 3.141592653589793
    set pts {}
    foreach {cx cy start} [list \
        [expr {$x + $w - $r}] [expr {$y + $r}] -90 \
        [expr {$x + $w - $r}] [expr {$y + $h - $r}] 0 \
        [expr {$x + $r}] [expr {$y + $h - $r}] 90 \
        [expr {$x + $r}] [expr {$y + $r}] 180] {
        for {set i 0} {$i <= $n} {incr i} {
            set a [expr {($start + 90.0 * $i / $n) * $pi / 180.0}]
            lappend pts [expr {int($cx + $r * cos($a) + 0.5)}] \
                        [expr {int($cy + $r * sin($a) + 0.5)}]
        }
    }
    return $pts
}

proc ::ui_round_rect {c x y w h {r 12} {fill "#232b34"} {outline "#4b586b"} {tags {}}} {
    set pts [::ui_round_points $x $y $w $h $r]
    if {$tags eq ""} {
        return [$c create polygon {*}$pts -fill $fill -outline $outline -width 1]
    }
    return [$c create polygon {*}$pts -fill $fill -outline $outline -width 1 -tags $tags]
}

proc ::ui_set_shape_colors {c shape variant state} {
    lassign [::ui_button_colors $variant $state] fill outline
    $c itemconfigure $shape -fill $fill -outline $outline
}

proc ::ui_button_enter {c shape variant} {
    $c configure -cursor hand2
    ::ui_set_shape_colors $c $shape $variant hover
}

proc ::ui_button_leave {c shape variant} {
    $c configure -cursor ""
    ::ui_set_shape_colors $c $shape $variant normal
}
