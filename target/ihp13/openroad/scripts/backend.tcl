# Copyright 2026 ETH Zurich and University of Bologna.
# Solderpad Hardware License, Version 0.51, see LICENSE for details.
# SPDX-License-Identifier: SHL-0.51
#
# Linear hard-macro flow for the dual-PHY HyperBus backend.

proc env_default {name default} {
  if {[info exists ::env($name)] && $::env($name) ne ""} {
    return $::env($name)
  }
  return $default
}

set design_name hyperbus_backend_macro
set script_dir [file dirname [file normalize [info script]]]
set target_dir [file normalize [file join $script_dir ../..]]
set tech_dir [env_default EZ130_ROOT \
  /foss/pdks/ihp-sg13g2/libs.ref/ez130_8t]
set build_dir [file join $target_dir openroad build backend]
set report_dir [file join $target_dir openroad reports backend]
set out_dir [file join $target_dir openroad out backend]

set netlist [file join $target_dir yosys out ${design_name}.v]
set delay_dir [file join $target_dir openroad out delay_line]
set delay_lef [file join $delay_dir hyperbus_delay.lef]
set delay_lib_early [file join $delay_dir hyperbus_delay_early.lib]
set delay_lib_late [file join $delay_dir hyperbus_delay_late.lib]
set lib_tt [file join $tech_dir lib ez130_8t_tt_1p20v_25c.lib.gz]
set tech_lef [file join $tech_dir lef ez130_sg13cmos5l_tech.lef]
set cell_lef [file join $tech_dir lef ez130_8t.lef]

foreach path [list $netlist $delay_lef $delay_lib_early $delay_lib_late] {
  if {![file readable $path]} {
    error "Missing input $path"
  }
}

file mkdir $build_dir
file mkdir $report_dir
file mkdir $out_dir
set_thread_count 8

read_liberty $lib_tt
read_liberty $delay_lib_early
read_liberty $delay_lib_late
define_scene tt -liberty_min [list $lib_tt $delay_lib_early] -liberty_max [list $lib_tt $delay_lib_late]
read_lef -tech $tech_lef
read_lef $cell_lef
read_lef $delay_lef
read_verilog $netlist
link_design $design_name
read_sdc [file join $script_dir .. src backend.sdc]

set_wire_rc -signal -layer Metal3
set_wire_rc -clock -layer Metal3
set hold_repair_margin 0.10

# A tall floorplan blocks fewer coarse over-macro routing tracks.
set die_w 270.0
set die_h 320.0
set margin_x 4.20
set margin_y 6.72
initialize_floorplan \
  -die_area "0 0 $die_w $die_h" \
  -core_area "$margin_x $margin_y [expr {$die_w - $margin_x}] [expr {$die_h - $margin_y}]" \
  -site CoreSite
make_tracks

add_global_connection -net VDD -inst_pattern .* -pin_pattern VDD -power
add_global_connection -net VSS -inst_pattern .* -pin_pattern VSS -ground
global_connect

source [file join $script_dir place_macrocell.tcl]

proc find_macrocell {fragments} {
  set matches {}
  foreach inst [[ord::get_db_block] getInsts] {
    set name [$inst getName]
    set match 1
    foreach fragment $fragments {
      if {[string first $fragment $name] < 0} {
        set match 0
        break
      }
    }
    if {$match} {
      lappend matches $inst
    }
  }
  if {[llength $matches] != 1} {
    set available {}
    foreach inst [[ord::get_db_block] getInsts] {
      if {[[$inst getMaster] getName] eq "hyperbus_delay"} {
        lappend available [$inst getName]
      }
    }
    error "Expected one macro matching '$fragments', found [llength $matches]; available: $available"
  }
  return [lindex $matches 0]
}

set site_h 3.36
set delay_h 36.96
set core_top [expr {floor(($die_h - $margin_y) / $site_h) * $site_h}]
set delay_x [expr {$die_w - $margin_x - 40.0}]
set delay_bottom_y [expr {$margin_y + 6 * $site_h}]
set delay_top_y [expr {$core_top - $delay_h}]
set delay_step [expr {
  floor((($delay_top_y - $delay_bottom_y) / 3.0) / $site_h) * $site_h
}]
foreach phy {0 1} {
  set tx_path [format {gen_tx_clk_delay\[%d\]} $phy]
  set rx_path [format {gen_phy\[%d\]} $phy]
  set tx_y [expr {$delay_bottom_y + (1 + 2 * $phy) * $delay_step}]
  set rx_y [expr {$delay_bottom_y + 2 * $phy * $delay_step}]
  place_macrocell [find_macrocell [list $tx_path i_tx_clk_delay \
    i_delay_tx_clk_90]] $delay_x $tx_y
  place_macrocell [find_macrocell [list $rx_path i_delay_rx_rwds_90]] \
    $delay_x $rx_y
}

# Keep well/substrate contacts within the library's 20 um latch-up limit.
tapcell -tapcell_master WELLTAP -distance 20 \
  -halo_width_x 1.68 -halo_width_y 0
global_connect

# System-facing pins are left, except the wide config bus on top; pad-facing HyperBus pins are right.
set_io_pin_constraint -pin_names {
  clk_i rst_ni test_mode_i
  cfg_apply_valid_i cfg_apply_ready_o busy_o
  req_i* rsp_o*
} -region left:*
set_io_pin_constraint -pin_names {cfg_apply_i*} -region top:*
set_io_pin_constraint -pin_names {hyper_*} -region right:*
set_pin_length -hor_length 0.84 -ver_length 0.84
place_pins -hor_layers Metal3 -ver_layers Metal2 -min_distance 0.84

# Standard-cell rails plus a sparse Metal4 mesh. TopMetal1 remains unused so
# integrators can route over the macro.
set_voltage_domain -name CORE -power VDD -ground VSS
define_pdn_grid -name core_grid -voltage_domains CORE
add_pdn_stripe -grid core_grid -layer Metal1 -width 0.32 -offset 0 -followpins
add_pdn_stripe -grid core_grid -layer Metal4 -width 1.0 -pitch 70.0 \
  -offset 20.0 -starts_with POWER
add_pdn_connect -grid core_grid -layers {Metal4 Metal1}
pdngen -failed_via_report [file join $report_dir pdngen.rpt]

repair_tie_fanout TIEHI/Y
repair_tie_fanout TIELO/Y
repair_design

global_connect

global_placement -density 0.81 \
  -overflow 0.05 \
  -routability_driven \
  -timing_driven
detailed_placement
improve_placement
optimize_mirroring
check_placement -verbose

estimate_parasitics -placement
repair_timing -setup
detailed_placement

# TritonCTS cannot resolve escaped hierarchical net names through -clk_nets.
# Give generated TX and RWDS sample clocks simple physical names.
set cts_clk_nets [list clk_i]
set tx_clk_idx 0
foreach net [[ord::get_db_block] getNets] {
  if {[string match *clk_tx* [$net getName]]} {
    set net_name hyper_tx_clk_$tx_clk_idx
    odb::dbNet_rename $net $net_name
    lappend cts_clk_nets $net_name
    incr tx_clk_idx
  }
}
if {$tx_clk_idx != 2} {
  error "Expected two per-PHY TX clocks, found $tx_clk_idx"
}
set rwds_sample_idx 0
foreach net [[ord::get_db_block] getNets] {
  if {[string match *rx_rwds_clk_n* [$net getName]]} {
    set net_name rwds_sample_clk_$rwds_sample_idx
    odb::dbNet_rename $net $net_name
    lappend cts_clk_nets $net_name
    incr rwds_sample_idx
  }
}
if {$rwds_sample_idx != 2} {
  error "Expected two generated RWDS sample clocks, found $rwds_sample_idx"
}

clock_tree_synthesis \
  -buf_list {BUFX3 BUFX6 BUFX12} \
  -root_buf BUFX12 \
  -clk_nets $cts_clk_nets \
  -sink_clustering_enable \
  -sink_clustering_size 15 \
  -repair_clock_nets \
  -no_insertion_delay
detailed_placement
set_propagated_clock [get_clocks {
  clk_sys clk_hyper_tx_* clk_hyper_ck_* clk_rwds_edge_*
  clk_rwds_capture_* clk_rwds_sample_*
}]
estimate_parasitics -placement
repair_timing -setup

write_db [file join $build_dir post_cts.odb]
report_checks -path_delay min -group_path_count 20 \
  -format full_clock_expanded > [file join $report_dir hold_before_repair.rpt]
report_checks -path_delay max -group_path_count 20 \
  -format full_clock_expanded > [file join $report_dir setup_before_repair.rpt]
repair_timing -hold -hold_margin $hold_repair_margin
detailed_placement
check_placement -verbose

set_routing_layers -signal Metal2-Metal4 -clock Metal2-Metal4

# Yosys emits local supply nets for constant structs. They are driven by tie
# cells and must be detail-routed as signals, not mistaken for PDN nets.
foreach net [[ord::get_db_block] getNets] {
  set net_name [$net getName]
  set signal_type [$net getSigType]
  if {$net_name ni {VDD VSS} && $signal_type in {POWER GROUND}} {
    $net setSigType SIGNAL
  }
}

set guide_file [file join $report_dir route.guide]
set congestion_report [file join $report_dir route_congestion.rpt]
set drc_report [file join $report_dir route_drc.rpt]
file delete -force $drc_report
global_route \
  -guide_file $guide_file \
  -congestion_report_file $congestion_report \
  -allow_congestion

estimate_parasitics -global_routing
repair_design
repair_timing -setup
repair_timing -hold -hold_margin $hold_repair_margin
detailed_placement

global_route -start_incremental -allow_congestion
detailed_placement
global_route -end_incremental \
  -guide_file $guide_file \
  -congestion_report_file $congestion_report \
  -allow_congestion

detailed_route \
  -output_drc $drc_report \
  -save_guide_updates \
  -clean_patches \
  -verbose 1

set filler_cells {DECAP32 DECAP16 DECAP8 DECAP4 FILLER2 FILLER1}
filler_placement $filler_cells
global_connect

estimate_parasitics -global_routing
source [file join $script_dir backend_reports.tcl]

write_def [file join $out_dir ${design_name}.def]
write_db [file join $out_dir ${design_name}.odb]
write_abstract_lef [file join $out_dir ${design_name}.lef]
write_sdc [file join $out_dir ${design_name}.sdc]
write_sdf [file join $out_dir ${design_name}.sdf]
read_sdc [file join $script_dir .. src backend_timing_model.sdc]
write_timing_model [file join $out_dir ${design_name}.lib]

write_verilog -remove_cells [concat $filler_cells WELLTAP] \
  [file join $out_dir ${design_name}.v]
set raw_lvs_netlist [file join $build_dir ${design_name}_lvs.raw.v]
write_verilog -include_pwr_gnd $raw_lvs_netlist
set in_fp [open $raw_lvs_netlist r]
set out_fp [open [file join $out_dir ${design_name}_lvs.v] w]
while {[gets $in_fp line] >= 0} {
  if {[regexp {^([ \t]*(FILLERX?[0-9]+|DECAP[0-9]+|WELLTAP)[ \t]+[^ \t]+)[ \t]*\(\);$} \
      $line _ physical_inst]} {
    puts $out_fp "$physical_inst (.VDD(VDD), .VSS(VSS));"
  } else {
    puts $out_fp $line
  }
}
close $in_fp
close $out_fp
file delete -force $raw_lvs_netlist
set raw_stub_netlist [file join $out_dir ${design_name}.stub.raw.v]
write_verilog -include_pwr_gnd -remove_cells * $raw_stub_netlist
set in_fp [open $raw_stub_netlist r]
set out_fp [open [file join $out_dir ${design_name}.stub.v] w]
while {[gets $in_fp line] >= 0} {
  if {[regexp {^[ \t]*wire([ \t]|\[|\\)} $line]} {
    continue
  }
  puts $out_fp $line
}
close $in_fp
close $out_fp
file delete -force $raw_stub_netlist
