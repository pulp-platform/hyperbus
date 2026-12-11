# Copyright 2023 ETH Zurich and University of Bologna.
# Solderpad Hardware License, Version 0.51, see LICENSE for details.
# SPDX-License-Identifier: SHL-0.51

proc set_delay_case {value} {
  for {set bit 0} {$bit < 8} {incr bit} {
    set bit_value [expr {($value >> $bit) & 1}]
    set_case_analysis $bit_value [get_ports [format {delay_i[%d]} $bit]]
  }
}

proc extract_arrival_time {report_path} {
  set fp [open $report_path r]
  set text [read $fp]
  close $fp

  if {[string first "No paths found" $text] >= 0} {
    return "NO_PATH"
  }

  set arrival "NA"
  foreach line [split $text "\n"] {
    if {[regexp {^[[:space:]]*([-+]?[0-9]+[.][0-9]+)[[:space:]]+data arrival time} $line -> value]} {
      set arrival $value
      break
    }
  }
  return $arrival
}

proc delay_case_fields {value} {
  set fine_code [expr {$value & 0x1f}]
  set fine_tap [expr {$fine_code >> 1}]
  set coarse [expr {($value >> 5) & 0x3}]
  return [list $fine_code $fine_tap $coarse]
}

proc append_case_header {report_path label value} {
  lassign [delay_case_fields $value] fine_code fine_tap coarse

  set fp [open $report_path a]
  puts $fp ""
  puts $fp "========================================================================"
  puts $fp [format "Case %-18s delay_i=0x%02X fine_code=%2d fine_tap=%2d coarse=%1d" \
                 $label $value $fine_code $fine_tap $coarse]
  puts $fp "========================================================================"
  close $fp
}

proc append_summary_case {summary_path detail_path label value} {
  set_delay_case $value

  set report_dir [file dirname $summary_path]
  set min_tmp [file join $report_dir .timing_min.tmp]
  set max_tmp [file join $report_dir .timing_max.tmp]

  report_checks -from [get_ports in_i] -to [get_ports out_o] \
                -path_delay min \
                -format full_clock_expanded \
                -digits 4 > $min_tmp
  set min_arrival [extract_arrival_time $min_tmp]

  report_checks -from [get_ports in_i] -to [get_ports out_o] \
                -path_delay max \
                -format full_clock_expanded \
                -digits 4 > $max_tmp
  set max_arrival [extract_arrival_time $max_tmp]

  lassign [delay_case_fields $value] fine_code fine_tap coarse
  set fp [open $summary_path a]
  puts $fp [format "%-24s  0x%02X       %2d       %2d      %1d       %10s     %10s" \
                 $label $value $fine_code $fine_tap $coarse $min_arrival $max_arrival]
  close $fp

  if {$detail_path ne ""} {
    append_case_header $detail_path $label $value
    set dst [open $detail_path a]
    foreach tmp [list $min_tmp $max_tmp] {
      set src [open $tmp r]
      puts -nonewline $dst [read $src]
      close $src
    }
    close $dst
  }

  file delete -force $min_tmp $max_tmp
}

proc init_timing_summary {summary_path detail_path} {
  set fp [open $summary_path w]
  puts $fp "Delay-line timing sweep with set_case_analysis on delay_i[7:0]."
  puts $fp "Fine delay uses 16 physical taps; delay_i[0] selects a post-fine LSB trim path."
  puts $fp "Fine cells: [join [fine_fwd_masters] /] forward and [join [fine_ret_masters] /] return."
  puts $fp "LSB trim cells: [fine_lsb_buf_cell] into [fine_lsb_mux_cell]."
  puts $fp "Coarse delay has four mux-selected configurations; delay_i[7] is unused."
  puts $fp "All values are data arrival times in ns from in_i to out_o."
  puts $fp ""
  close $fp

  if {$detail_path ne ""} {
    set fp [open $detail_path w]
    puts $fp "Detailed delay-line timing sweep with set_case_analysis on delay_i[7:0]."
    puts $fp "Each case includes min and max report_checks from in_i to out_o."
    close $fp
  }
}

proc append_summary_header {summary_path title} {
  set fp [open $summary_path a]
  puts $fp ""
  puts $fp $title
  puts $fp "label                       delay_i  fine_code  fine_tap  coarse   min_arrival   max_arrival"
  puts $fp "--------------------------------------------------------------------------------------------"
  close $fp
}

proc report_delay_sweeps {summary_path detail_path} {
  init_timing_summary $summary_path $detail_path

  append_summary_header $summary_path "Fine sweep, coarse=0"
  for {set fine_code 0} {$fine_code < 32} {incr fine_code} {
    set label [format "fine%02d_coarse0" $fine_code]
    append_summary_case $summary_path $detail_path $label $fine_code
  }

  append_summary_header $summary_path "Coarse sweep, fine=0/16/31"
  foreach fine_code {0 16 31} {
    for {set coarse 0} {$coarse < 4} {incr coarse} {
      set value [expr {($coarse << 5) | $fine_code}]
      set label [format "fine%02d_coarse%d" $fine_code $coarse]
      append_summary_case $summary_path $detail_path $label $value
    }
  }
}

proc report_delay_cases {report_path} {
  set fp [open $report_path w]
  puts $fp "Delay-line timing with set_case_analysis on delay_i[7:0]."
  puts $fp "Fine delay uses 16 physical taps; delay_i[0] selects a post-fine LSB trim path."
  puts $fp "Fine cells: [join [fine_fwd_masters] /] forward and [join [fine_ret_masters] /] return."
  puts $fp "LSB trim cells: [fine_lsb_buf_cell] into [fine_lsb_mux_cell]."
  puts $fp "No repair_design, repair_timing, or remove_buffers is run in this flow."
  close $fp

  foreach case {
    {fine_code0_coarse0   0x00}
    {fine_code1_coarse0   0x01}
    {fine_code2_coarse0   0x02}
    {fine_code16_coarse0  0x10}
    {fine_code30_coarse0  0x1e}
    {fine_code31_coarse0  0x1f}
    {fine_code0_coarse1   0x20}
    {fine_code0_coarse2   0x40}
    {fine_code0_coarse3   0x60}
    {fine_code31_coarse3  0x7f}
  } {
    set label [lindex $case 0]
    set value [expr {[lindex $case 1]}]
    set_delay_case $value
    append_case_header $report_path $label $value

    report_checks -from [get_ports in_i] -to [get_ports out_o] \
                  -path_delay min \
                  -format full_clock_expanded \
                  -digits 4 >> $report_path
    report_checks -from [get_ports in_i] -to [get_ports out_o] \
                  -path_delay max \
                  -format full_clock_expanded \
                  -digits 4 >> $report_path
  }
}

proc write_delay_line_documentation_image {image_path} {
  # OpenROAD's save_image starts Qt internally; offscreen mode keeps batch runs
  # usable in the container without an X display.
  set ::env(QT_QPA_PLATFORM) offscreen

  file delete -force $image_path
  set area [ord::get_die_area]
  set controls {}
  lappend controls [list "*" false]
  lappend controls [list "Layers/*" true]
  lappend controls [list "Nets/*" true]
  lappend controls [list "Shape Types/*" true]
  lappend controls [list "Instances/*" true]
  lappend controls [list "Misc/Instances/Names" true]
  lappend controls [list "Misc/Scale bar" true]
  lappend controls [list "Misc/Detailed view" true]
  lappend controls [list "Misc/Module view" false]
  lappend controls [list "Heat Maps/*" false]

  set cmd [list save_image -area $area -resolution 0.0175]
  foreach opt $controls {
    lappend cmd -display_option $opt
  }
  lappend cmd $image_path
  eval $cmd

  if {![file exists $image_path] || [file size $image_path] == 0} {
    error "Failed to write delay-line documentation image: $image_path"
  }
}

proc svg_escape {text} {
  set escaped [string map {& &amp; < &lt; > &gt; \" &quot;} $text]
  return $escaped
}

proc svg_rect {fp scale margin_x margin_y x_min y_min x_max y_max fill stroke opacity {stroke_width 1}} {
  global core_h
  set x [expr {$margin_x + ($x_min * $scale)}]
  set y [expr {$margin_y + (($core_h - $y_max) * $scale)}]
  set w [expr {($x_max - $x_min) * $scale}]
  set h [expr {($y_max - $y_min) * $scale}]
  puts $fp [format {  <rect x="%.3f" y="%.3f" width="%.3f" height="%.3f" fill="%s" stroke="%s" stroke-width="%s" opacity="%s"/>} \
                $x $y $w $h $fill $stroke $stroke_width $opacity]
}

proc svg_inst_group {inst_name master_name} {
  if {$master_name eq "WELLTAP" || [string first "WELLTAP" $inst_name] >= 0} {
    return welltap
  } elseif {[string match "FILLER*" $master_name]} {
    return filler
  } elseif {[string first "i_dline_16taps" $inst_name] >= 0} {
    return fine
  } elseif {[string first "gen_coarse_lines" $inst_name] >= 0 ||
            [string first "coarse_mux" $inst_name] >= 0 ||
            $inst_name eq "i_coarse_mux" ||
            $inst_name eq "i_fine_lsb_buf" ||
            $inst_name eq "i_fine_lsb_mux"} {
    return coarse
  }
  return control
}

proc write_delay_line_pin_map {svg_path} {
  global core_w core_h DESIGN_NAME

  set scale 34.0
  set margin_l 130
  set margin_t 115
  set margin_r 100
  set margin_b 90
  set svg_w [expr {$margin_l + ($core_w * $scale) + $margin_r}]
  set svg_h [expr {$margin_t + ($core_h * $scale) + $margin_b}]

  set display_name hyperbus_delay
  if {[info exists DESIGN_NAME]} {
    set display_name $DESIGN_NAME
  }

  set block [ord::get_db_block]
  set inst_data {}
  set has_welltaps 0

  foreach inst [$block getInsts] {
    set bbox [$inst getBBox]
    set x0 [ord::dbu_to_microns [$bbox xMin]]
    set y0 [ord::dbu_to_microns [$bbox yMin]]
    set x1 [ord::dbu_to_microns [$bbox xMax]]
    set y1 [ord::dbu_to_microns [$bbox yMax]]
    set inst_name [$inst getName]
    set master_name [[$inst getMaster] getName]
    set group [svg_inst_group $inst_name $master_name]
    if {$group eq "welltap"} {
      set has_welltaps 1
    }
    lappend inst_data [list $group $x0 $y0 $x1 $y1]
  }

  set fp [open $svg_path w]
  puts $fp [format {<svg xmlns="http://www.w3.org/2000/svg" width="%.0f" height="%.0f" viewBox="0 0 %.0f %.0f">} \
                $svg_w $svg_h $svg_w $svg_h]
  puts $fp {  <style>
    text { font-family: DejaVu Sans, Arial, sans-serif; font-size: 15px; }
    .small { font-size: 12px; fill: #172033; }
    .pin { font-size: 13px; font-weight: 700; }
    .rail { font-size: 12px; font-weight: 700; fill: #ffffff; }
    .title { font-size: 22px; font-weight: 700; fill: #172033; }
  </style>}
  puts $fp {  <rect x="0" y="0" width="100%" height="100%" fill="#ffffff"/>}
  puts $fp [format {  <text class="title" x="%d" y="32">%s pin and power-rail map</text>} \
              $margin_l [svg_escape $display_name]]
  if {$has_welltaps} {
    puts $fp [format {  <text class="small" x="%d" y="54">Blue rails are VSS, red rails are VDD; yellow boxes are signal pins; teal cells are edge well taps.</text>} $margin_l]
  } else {
    puts $fp [format {  <text class="small" x="%d" y="54">Blue rails are VSS, red rails are VDD; yellow boxes are signal pins.</text>} $margin_l]
  }

  svg_rect $fp $scale $margin_l $margin_t 0 0 $core_w $core_h "#f7f8fb" "#1f2937" 1.0 1.2

  foreach inst $inst_data {
    lassign $inst group x0 y0 x1 y1
    if {$group eq "filler"} {
      svg_rect $fp $scale $margin_l $margin_t $x0 $y0 $x1 $y1 "#eef2f7" "#cbd5e1" 0.70 0.35
    } elseif {$group eq "welltap"} {
      svg_rect $fp $scale $margin_l $margin_t $x0 $y0 $x1 $y1 "#2dd4bf" "#0f766e" 0.86 0.80
    } elseif {$group eq "fine"} {
      svg_rect $fp $scale $margin_l $margin_t $x0 $y0 $x1 $y1 "#34d399" "#047857" 0.78 0.65
    } elseif {$group eq "coarse"} {
      svg_rect $fp $scale $margin_l $margin_t $x0 $y0 $x1 $y1 "#60a5fa" "#1d4ed8" 0.78 0.65
    } elseif {$group eq "control"} {
      svg_rect $fp $scale $margin_l $margin_t $x0 $y0 $x1 $y1 "#f59e0b" "#92400e" 0.78 0.65
    } else {
      svg_rect $fp $scale $margin_l $margin_t $x0 $y0 $x1 $y1 "#94a3b8" "#475569" 0.68 0.45
    }
  }

  foreach bterm [$block getBTerms] {
    set name [$bterm getName]
    if {$name eq "VDD"} {
      set fill "#e84a5f"
      set stroke "#9f1239"
      set text_fill "#ffffff"
    } elseif {$name eq "VSS"} {
      set fill "#2f80ed"
      set stroke "#1d4ed8"
      set text_fill "#ffffff"
    } else {
      set fill "#ffd166"
      set stroke "#8a5a00"
      set text_fill "#4a3500"
    }

    foreach bpin [$bterm getBPins] {
      foreach box [$bpin getBoxes] {
        set x0 [ord::dbu_to_microns [$box xMin]]
        set y0 [ord::dbu_to_microns [$box yMin]]
        set x1 [ord::dbu_to_microns [$box xMax]]
        set y1 [ord::dbu_to_microns [$box yMax]]
        svg_rect $fp $scale $margin_l $margin_t $x0 $y0 $x1 $y1 $fill $stroke 0.88 1.0

        set cx [expr {$margin_l + (($x0 + $x1) * 0.5 * $scale)}]
        set cy [expr {$margin_t + (($core_h - (($y0 + $y1) * 0.5)) * $scale)}]
        set safe_name [svg_escape $name]
        if {$name eq "VDD" || $name eq "VSS"} {
          puts $fp [format {  <text class="rail" x="%.3f" y="%.3f" text-anchor="end" dominant-baseline="middle" fill="%s">%s</text>} \
                    [expr {$margin_l + ($core_w * $scale) - 10}] $cy $text_fill $safe_name]
        } elseif {$x1 < 1.0} {
          puts $fp [format {  <line x1="%.3f" y1="%.3f" x2="%d" y2="%.3f" stroke="%s" stroke-width="1"/>} \
                    $cx $cy [expr {$margin_l - 8}] $cy $stroke]
          puts $fp [format {  <text class="pin" x="%d" y="%.3f" text-anchor="end" dominant-baseline="middle" fill="%s">%s</text>} \
                    [expr {$margin_l - 14}] $cy $text_fill $safe_name]
        } elseif {$x0 > [expr {$core_w - 1.0}]} {
          set lx [expr {$margin_l + ($core_w * $scale) + 12}]
          puts $fp [format {  <line x1="%.3f" y1="%.3f" x2="%.3f" y2="%.3f" stroke="%s" stroke-width="1"/>} \
                    $cx $cy [expr {$lx - 6}] $cy $stroke]
          puts $fp [format {  <text class="pin" x="%.3f" y="%.3f" dominant-baseline="middle" fill="%s">%s</text>} \
                    $lx $cy $text_fill $safe_name]
        } elseif {$y0 > [expr {$core_h - 2.0}]} {
          set label_y [expr {$margin_t - 16}]
          set line_y [expr {$margin_t - 8}]
          puts $fp [format {  <line x1="%.3f" y1="%.3f" x2="%.3f" y2="%.3f" stroke="%s" stroke-width="1"/>} \
                    $cx $cy $cx $line_y $stroke]
          puts $fp [format {  <text class="pin" x="%.3f" y="%.3f" text-anchor="middle" fill="%s">%s</text>} \
                    $cx $label_y $text_fill $safe_name]
        }
      }
    }
  }

  puts $fp [format {  <text class="small" x="%d" y="%.0f">Macro size: %.2f um x %.2f um</text>} \
              $margin_l [expr {$svg_h - 28}] $core_w $core_h]
  puts $fp {</svg>}
  close $fp
}

proc check_design {report_path} {
  set fp [open $report_path w]
  puts $fp "Design checks after global-routing parasitic timing setup."
  puts $fp "This flow does not run repair_design or repair_timing; max slew/cap/fanout violations are reported here instead."
  puts $fp ""
  puts $fp "========================================================================"
  puts $fp "check_setup -verbose"
  puts $fp "========================================================================"
  close $fp

  check_setup -verbose >> $report_path

  set fp [open $report_path a]
  puts $fp ""
  puts $fp "========================================================================"
  puts $fp "report_checks -unconstrained"
  puts $fp "========================================================================"
  close $fp
  report_checks -unconstrained \
                -fields {slew capacitance fanout} \
                -format full_clock_expanded \
                -digits 4 >> $report_path

  set fp [open $report_path a]
  puts $fp ""
  puts $fp "========================================================================"
  puts $fp "report_check_types -max_slew -max_capacitance -max_fanout -violators"
  puts $fp "========================================================================"
  close $fp
  report_check_types -max_slew -max_capacitance -max_fanout \
                     -violators -max_count 100000 >> $report_path

  set tmp_path [file join [file dirname $report_path] .check_design_violations.tmp]
  report_check_types -max_slew -max_capacitance -max_fanout \
                     -violators -max_count 100000 > $tmp_path
  set violations [file size $tmp_path]
  file delete -force $tmp_path
  if {$violations > 0} {
    error "Design electrical violations found; see $report_path"
  }
}
