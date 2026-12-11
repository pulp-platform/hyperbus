# Copyright 2023 ETH Zurich and University of Bologna.
# Solderpad Hardware License, Version 0.51, see LICENSE for details.
# SPDX-License-Identifier: SHL-0.51

proc fine_fwd_masters {} {
  return {NAND2X2 NOR2X2}
}

proc fine_ret_masters {} {
  return {AOI21X2 OAI21X2}
}

proc fine_lsb_mux_cell {} {
  return MUXI2X1
}

proc fine_lsb_buf_cell {} {
  return BUFX3
}

proc snap_up {value step} {
  return [expr {ceil(($value - 1.0e-9) / $step) * $step}]
}

proc master_width {name} {
  set master [[ord::get_db] findMaster $name]
  if {$master == "NULL"} {
    error "Cannot find master $name"
  }
  return [ord::dbu_to_microns [$master getWidth]]
}

proc max_master_width {names} {
  set width 0.0
  foreach name $names {
    set width [expr {max($width, [master_width $name])}]
  }
  return $width
}

proc place_inst {inst x y orient {status FIRM}} {
  global site_h
  set row [expr {int(floor(($y / $site_h) + 0.5))}]
  if {[expr {$row % 2}] != 0} {
    switch -- $orient {
      R0 { set orient MX }
      MY { set orient R180 }
    }
  }

  $inst setLocationOrient $orient
  $inst setLocation [ord::microns_to_dbu $x] [ord::microns_to_dbu $y]
  $inst setPlacementStatus $status
}

proc find_inst {patterns} {
  set matches {}
  foreach inst [[ord::get_db_block] getInsts] {
    set name [$inst getName]
    set found 1
    foreach pattern $patterns {
      if {[string first $pattern $name] < 0} {
        set found 0
        break
      }
    }
    if {$found} {
      lappend matches $inst
    }
  }

  if {[llength $matches] != 1} {
    set names {}
    foreach inst $matches {
      lappend names [$inst getName]
    }
    error "Expected one instance matching '$patterns', found [llength $matches]: $names"
  }
  return [lindex $matches 0]
}

proc fine_inst {idx suffix} {
  return [find_inst [list i_dline_16taps [format {dline_cells\[%d\]} $idx] $suffix]]
}

proc compute_floorplan {} {
  global site_w site_h fine_taps fine_cells_per_column
  global coarse_lines coarse_cells coarse_cells_per_row
  global fine_rows coarse_rows core_w core_h width_pad_sites
  global add_edge_welltaps edge_welltap_cell edge_welltap_width

  set coarse_rows_per_line [expr {
    int(ceil(double($coarse_cells) / $coarse_cells_per_row))
  }]
  set coarse_delay_rows [expr {$coarse_lines * $coarse_rows_per_line}]
  set coarse_rows [expr {$coarse_delay_rows + 1}]

  set w_fwd  [max_master_width [fine_fwd_masters]]
  set w_ret  [max_master_width [fine_ret_masters]]
  set w_inv  [master_width INVX1]
  set fine_columns [expr {int(ceil(double($fine_taps) / $fine_cells_per_column))}]
  set fine_rows $fine_cells_per_column
  set fine_slot [snap_up [expr {$w_fwd + $w_ret + $w_inv}] $site_w]
  set fine_width [expr {$fine_columns * $fine_slot}]

  set w_dly [master_width DLY1X2]
  set w_mux [master_width MUX2X1]
  set w_out [master_width MUX2X2]
  set w_lsb_buf [master_width [fine_lsb_buf_cell]]
  set w_lsb_mux [master_width [fine_lsb_mux_cell]]
  set coarse_pitch [snap_up $w_dly $site_w]
  set coarse_delay_width [expr {$coarse_cells_per_row * $coarse_pitch}]
  set coarse_mux_width [expr {(3 * $w_mux) + $w_out}]
  set lsb_width [expr {$w_lsb_buf + $w_lsb_mux}]
  set coarse_width [expr {max($coarse_delay_width, $lsb_width + $coarse_mux_width)}]

  set row_width [snap_up [expr {max($fine_width, $coarse_width)}] $site_w]
  set total_rows [expr {$coarse_rows + $fine_rows}]
  set edge_welltap_width 0.0
  if {$add_edge_welltaps} {
    set edge_welltap_width [master_width $edge_welltap_cell]
  }

  set core_w [snap_up [expr {$row_width + ($width_pad_sites * $site_w) + \
                             (2 * $edge_welltap_width)}] $site_w]
  set core_h [expr {$total_rows * $site_h}]
}

proc place_fine_delay_line {fine_taps cells_per_column x0 y_top site_h site_w} {
  if {[expr {$fine_taps % $cells_per_column}] != 0} {
    error "fine_cells_per_column must divide the fine tap count"
  }

  set w_fwd [max_master_width [fine_fwd_masters]]
  set w_ret [max_master_width [fine_ret_masters]]
  set w_inv [master_width INVX1]
  set even_fwd_w [master_width NOR2X2]
  set even_ret_w [master_width OAI21X2]
  set odd_fwd_w [master_width NAND2X2]
  set odd_ret_w [master_width AOI21X2]
  set slot_w [snap_up [expr {$w_fwd + $w_ret + $w_inv}] $site_w]
  set columns [expr {$fine_taps / $cells_per_column}]

  for {set col 0} {$col < $columns} {incr col} {
    set dir [expr {($col % 2) == 0 ? 1 : -1}]
    set x [expr {$x0 + $col * $slot_w}]

    for {set local 0} {$local < $cells_per_column} {incr local} {
      set idx [expr {$col * $cells_per_column + $local}]
      if {[expr {$idx % 2}] == 0} {
        set fwd_w $even_fwd_w
        set ret_w $even_ret_w
      } else {
        set fwd_w $odd_fwd_w
        set ret_w $odd_ret_w
      }

      if {$dir > 0} {
        set y [expr {$y_top - (($cells_per_column - $local) * $site_h)}]
        set x_cell $x
        place_inst [fine_inst $idx i_fwd_gate] $x_cell $y R0
        set x_cell [snap_up [expr {$x_cell + $fwd_w}] $site_w]
        place_inst [fine_inst $idx i_sel_inv] $x_cell $y R0
        set x_cell [snap_up [expr {$x_cell + $w_inv}] $site_w]
        place_inst [fine_inst $idx i_ret_gate] $x_cell $y R0
      } else {
        set y [expr {$y_top - (($local + 1) * $site_h)}]
        set x_cell $x
        place_inst [fine_inst $idx i_ret_gate] $x_cell $y MY
        set x_cell [snap_up [expr {$x_cell + $ret_w}] $site_w]
        place_inst [fine_inst $idx i_sel_inv] $x_cell $y MY
        set x_cell [snap_up [expr {$x_cell + $w_inv}] $site_w]
        place_inst [fine_inst $idx i_fwd_gate] $x_cell $y MY
      }
    }
  }

  return [expr {$columns * $slot_w}]
}

proc place_coarse_delay {x0 y_top site_h site_w lines cells cells_per_row} {
  set w_dly [master_width DLY1X2]
  set w_mux [master_width MUX2X1]
  set w_out [master_width MUX2X2]
  set w_lsb_buf [master_width [fine_lsb_buf_cell]]
  set w_lsb_mux [master_width [fine_lsb_mux_cell]]
  set pitch [snap_up $w_dly $site_w]
  set rows_per_line [expr {int(ceil(double($cells) / $cells_per_row))}]
  set delay_rows [expr {$lines * $rows_per_line}]

  for {set line 0} {$line < $lines} {incr line} {
    for {set cell 0} {$cell < $cells} {incr cell} {
      set row [expr {$line * $rows_per_line + int($cell / $cells_per_row)}]
      set row_in_line [expr {$row % $rows_per_line}]
      set phys_row [expr {$delay_rows - (($line + 1) * $rows_per_line) + $row_in_line}]
      set local [expr {$cell % $cells_per_row}]
      set dir [expr {($phys_row % 2) == 0 ? 1 : -1}]
      set orient [expr {($phys_row % 2) == 0 ? "R0" : "MY"}]
      set y [expr {$phys_row * $site_h}]

      if {$dir > 0} {
        set x [expr {$x0 + $local * $pitch}]
      } else {
        set x [expr {$x0 + ($cells_per_row - 1 - $local) * $pitch}]
      }
      place_inst [find_inst [list [format {gen_coarse_lines\[%d\]} $line] \
                                  [format {gen_coarse_cells\[%d\]} $cell] \
                                  i_coarse_dly]] $x $y $orient
    }
  }

  set y_mux [expr {$delay_rows * $site_h}]
  set y_lsb $y_top
  set x $x0
  foreach name {coarse_mux_lo coarse_mux_hi coarse_mux_sel} {
    place_inst [find_inst [list $name]] $x $y_mux R0 PLACED
    set x [snap_up [expr {$x + $w_mux}] $site_w]
  }
  place_inst [find_inst [list i_coarse_mux]] $x $y_mux R0 PLACED

  set x $x0
  place_inst [find_inst [list i_fine_lsb_buf]] $x $y_lsb R0 PLACED
  set x [snap_up [expr {$x + $w_lsb_buf}] $site_w]
  place_inst [find_inst [list i_fine_lsb_mux]] $x $y_lsb R0 PLACED

  return [expr {max($cells_per_row * $pitch, \
                    $w_lsb_buf + $w_lsb_mux + (3 * $w_mux) + $w_out)}]
}

proc floorplan_delay_line {} {
  global site_w site_h fine_taps fine_cells_per_column fine_rows
  global coarse_lines coarse_cells coarse_cells_per_row coarse_rows
  global core_w core_h
  global add_edge_welltaps edge_welltap_cell edge_welltap_width

  compute_floorplan

  # Die and core are identical so this behaves like a large placed standard cell.
  initialize_floorplan -die_area "0 0 $core_w $core_h" \
                       -core_area "0 0 $core_w $core_h" \
                       -site CoreSite
  make_tracks

  if {$add_edge_welltaps} {
    set block [ord::get_db_block]
    set tap_master [[ord::get_db] findMaster $edge_welltap_cell]
    if {$tap_master == "NULL"} {
      error "Cannot find edge welltap master $edge_welltap_cell"
    }
    set rows [expr {int(round($core_h / $site_h))}]
    set right_x [expr {$core_w - $edge_welltap_width}]
    for {set row 0} {$row < $rows} {incr row} {
      set y [expr {$row * $site_h}]
      foreach {side x} [list L 0.0 R $right_x] {
        set inst [odb::dbInst_create $block $tap_master EDGE_WELLTAP_${side}_${row}]
        place_inst $inst $x $y R0 FIRM
      }
    }
  }

  add_global_connection -net VDD -inst_pattern .* -pin_pattern VDD -power
  add_global_connection -net VSS -inst_pattern .* -pin_pattern VSS -ground
  global_connect

  set_voltage_domain -name CORE -power VDD -ground VSS
  define_pdn_grid -name core_grid -voltage_domains CORE
  add_pdn_stripe -grid core_grid -layer Metal1 -width 0.32 -offset 0 \
                 -followpins
  set vdd_m2_offset [expr {$edge_welltap_width / 2.0}]
  set vss_m2_offset [expr {$core_w - $edge_welltap_width / 2.0}]
  add_pdn_stripe -grid core_grid -layer Metal2 -width 0.20 \
                 -offset $vdd_m2_offset \
                 -pitch 100.0 -number_of_straps 1 -nets {VDD} \
                 -extend_to_boundary
  add_pdn_stripe -grid core_grid -layer Metal2 -width 0.20 \
                 -offset $vss_m2_offset \
                 -pitch 100.0 -number_of_straps 1 -nets {VSS} \
                 -extend_to_boundary
  add_pdn_connect -grid core_grid -layers {Metal2 Metal1}

  set coarse_x0 $edge_welltap_width
  set coarse_top_y [expr {$coarse_rows * $site_h}]
  set fine_top_y [expr {$coarse_top_y + ($fine_rows * $site_h)}]

  set w_fwd [max_master_width [fine_fwd_masters]]
  set w_ret [max_master_width [fine_ret_masters]]
  set w_inv [master_width INVX1]
  set fine_slot [snap_up [expr {$w_fwd + $w_ret + $w_inv}] $site_w]
  set fine_columns [expr {int(ceil(double($fine_taps) / $fine_cells_per_column))}]
  set fine_x0 [snap_up [expr {$core_w - $edge_welltap_width - \
                               ($fine_columns * $fine_slot)}] $site_w]

  set fine_used_width [place_fine_delay_line $fine_taps $fine_cells_per_column \
                         $fine_x0 $fine_top_y $site_h $site_w]
  set coarse_used_width [place_coarse_delay $coarse_x0 $coarse_top_y $site_h $site_w \
                           $coarse_lines $coarse_cells $coarse_cells_per_row]
  puts "Manual vertical placement: fine_x0=$fine_x0 fine_width=$fine_used_width coarse_width=$coarse_used_width core=${core_w}x$core_h"

  # IO pins are placed after cell placement so global placement is driven only
  # by the manually arranged delay fabric and movable control/mux cells.
}

proc expose_power_rails_as_pins {core_w core_h site_h} {
  set block [ord::get_db_block]
  set tech [[ord::get_db] getTech]
  set m1 [$tech findLayer Metal1]
  set width [ord::microns_to_dbu $core_w]
  set height [ord::microns_to_dbu $core_h]
  set row_h [ord::microns_to_dbu $site_h]
  set half_rail [ord::microns_to_dbu 0.16]

  foreach {pin_name y_start} [list VSS 0 VDD $row_h] {
    set bterm [$block findBTerm $pin_name]
    if {$bterm == "NULL"} {
      error "Cannot find power pin $pin_name"
    }

    set old_bpins {}
    foreach bpin [$bterm getBPins] {
      lappend old_bpins $bpin
    }
    foreach bpin $old_bpins {
      odb::dbBPin_destroy $bpin
    }

    set bpin [odb::dbBPin_create $bterm]
    for {set y $y_start} {$y <= $height} {incr y [expr {2 * $row_h}]} {
      odb::dbBox_create $bpin $m1 0 [expr {$y - $half_rail}] \
                        $width [expr {$y + $half_rail}]
    }
    $bpin setPlacementStatus FIRM
  }
}
