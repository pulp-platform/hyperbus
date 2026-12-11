# Copyright 2023 ETH Zurich and University of Bologna.
# Solderpad Hardware License, Version 0.51, see LICENSE for details.
# SPDX-License-Identifier: SHL-0.51
#
# Linear delay-line backend flow for the ETHZ EZ 8-track standard-cell library.

proc env_default {name default} {
  if {[info exists ::env($name)] && $::env($name) ne ""} {
    return $::env($name)
  }
  return $default
}

set DESIGN_NAME hyperbus_delay
set script_dir  [file dirname [file normalize [info script]]]
set target_dir  [file normalize [file join $script_dir ../..]]
set tech_dir    [env_default EZ130_ROOT \
                  /foss/pdks/ihp-sg13g2/libs.ref/ez130_8t]
set build_dir   [file join $target_dir openroad build delay_line]
set report_dir  [file join $target_dir openroad reports delay_line]
set out_dir     [file join $target_dir openroad out delay_line]

source [file join $script_dir dline_floorplan.tcl]
source [file join $script_dir dline_reports.tcl]
source [file join $script_dir dline_timing.tcl]

set lib_tt   [file join $tech_dir lib ez130_8t_tt_1p20v_25c.lib.gz]
set lef_tech [file join $tech_dir lef ez130_sg13cmos5l_tech.lef]
set lef_cell [file join $tech_dir lef ez130_8t.lef]

puts "Fine cells: [join [fine_fwd_masters] /] forward, [join [fine_ret_masters] /] return; LSB trim: [fine_lsb_buf_cell] into [fine_lsb_mux_cell]"

file mkdir $build_dir
file mkdir $report_dir
file mkdir $out_dir

set netlist [env_default NETLIST \
              [file join $target_dir yosys out hyperbus_delay.v]]
set netlist [file normalize $netlist]
if {![file readable $netlist]} {
  error "Missing delay-line netlist $netlist; run yosys/run_delay_line.sh first"
}

read_liberty $lib_tt
read_lef -tech $lef_tech
read_lef $lef_cell
read_verilog $netlist
link_design $DESIGN_NAME

set_input_transition 0.05 [all_inputs]
set_load 0.01 [all_outputs]
set_input_delay 0.0 [all_inputs]
set_output_delay 0.0 [all_outputs]
set_min_delay 0.0 -from [all_inputs] -to [all_outputs]
set_max_delay 50.0 -from [all_inputs] -to [all_outputs]
set_max_fanout 12 [current_design]
set_thread_count 8

# Floorplan constants. `floorplan_delay_line` computes core_w/core_h from these.
set site_w 0.42
set site_h 3.36

set fine_taps 16
set fine_cells_per_column 4
set coarse_lines 3
set coarse_cells 20
set coarse_cells_per_row 10
set width_pad_sites 3
# Keep vertical power straps in dedicated welltap columns, clear of signal pins.
set add_edge_welltaps 1
set edge_welltap_cell WELLTAP

floorplan_delay_line

set_wire_rc -signal -layer Metal3
set_wire_rc -clock  -layer Metal3

# Delay and coarse path cells are firm. Let OpenROAD place and polish only the
# remaining decoder/control cells around the fixed delay fabric.
global_placement -skip_io -density 0.25
detailed_placement
improve_placement -max_displacement {10 2}
optimize_mirroring
improve_placement -max_displacement {10 2}
optimize_mirroring
detailed_placement -incremental
check_placement -verbose

set_io_pin_constraint \
  -pin_names {delay_i[0] delay_i[1] delay_i[2] delay_i[3] delay_i[4] delay_i[5] delay_i[6] delay_i[7] in_i} \
  -region left:*
set_io_pin_constraint \
  -pin_names {out_o} \
  -region right:*
set_pin_length -hor_length 0.84 -ver_length 0.84
place_pins -hor_layers Metal3 -ver_layers Metal2 -min_distance 0.84

set pdn_report [file join $report_dir pdngen.rpt]
set fp [open $pdn_report w]
close $fp
pdngen -failed_via_report $pdn_report

estimate_parasitics -placement
report_checks -path_delay min -format full_clock_expanded >  [file join $report_dir timings.rpt]
report_checks -path_delay max -format full_clock_expanded >> [file join $report_dir timings.rpt]

set_routing_layers -signal Metal2-Metal3 -clock Metal2-Metal3
set route_guide [file join $report_dir route.guide]
set route_congestion_report [file join $report_dir route_congestion.rpt]
set route_drc_report [file join $report_dir route_drc.rpt]
file delete -force $route_guide $route_congestion_report $route_drc_report
set fp [open $route_congestion_report w]
close $fp

global_route -guide_file $route_guide \
             -congestion_report_file $route_congestion_report \
             -verbose

estimate_parasitics -global_routing
detailed_route -output_drc $route_drc_report \
               -save_guide_updates \
               -verbose 1

check_setup -verbose > [file join $report_dir check_setup.rpt]

set filler_cells [list DECAP32 DECAP16 DECAP8 DECAP4 FILLER2 FILLER1]
filler_placement $filler_cells
check_design [file join $report_dir design_checks.rpt]
estimate_parasitics -global_routing

write_verilog -remove_cells [concat $filler_cells WELLTAP] \
  [file join $out_dir $DESIGN_NAME.v]

expose_power_rails_as_pins $core_w $core_h $site_h

set abstract_lef [file join $out_dir $DESIGN_NAME.lef]
write_abstract_lef $abstract_lef
write_def [file join $out_dir $DESIGN_NAME.def]
write_db [file join $out_dir $DESIGN_NAME.odb]

set raw_lvs_netlist [file join $out_dir ${DESIGN_NAME}_lvs.raw.v]
write_verilog -include_pwr_gnd $raw_lvs_netlist
set in_fp [open $raw_lvs_netlist r]
set out_fp [open [file join $out_dir ${DESIGN_NAME}_lvs.v] w]
while {[gets $in_fp line] >= 0} {
  if {[regexp {^([ \t]*(FILLERX?[0-9]+|DECAP[0-9]+|WELLTAP)[ \t]+[^ \t]+)[ \t]*\(\);$} \
      $line _ filler_inst]} {
    puts $out_fp "$filler_inst (.VDD(VDD),"
    puts $out_fp "    .VSS(VSS));"
    continue
  }
  puts $out_fp $line
}
close $in_fp
close $out_fp
file delete -force $raw_lvs_netlist

set raw_stub_netlist [file join $out_dir ${DESIGN_NAME}.stub.raw.v]
write_verilog -include_pwr_gnd -remove_cells * $raw_stub_netlist
set in_fp [open $raw_stub_netlist r]
set out_fp [open [file join $out_dir ${DESIGN_NAME}.stub.v] w]
while {[gets $in_fp line] >= 0} {
  if {[regexp {^[ \t]*wire([ \t]|\[|\\)} $line]} {
    continue
  }
  puts $out_fp $line
}
close $in_fp
close $out_fp
file delete -force $raw_stub_netlist

write_sdf [file join $out_dir $DESIGN_NAME.sdf]
write_sdc [file join $out_dir $DESIGN_NAME.sdc]

# Export the static TX and RX operating points from the same physical macro.
write_delay_line_timing $out_dir $DESIGN_NAME global_routing

report_delay_cases [file join $report_dir timings_case_analysis.rpt]
report_delay_sweeps [file join $report_dir timings_sweep.rpt] \
                    [file join $report_dir timings_sweep_detail.rpt]
write_delay_line_documentation_image [file join $report_dir ${DESIGN_NAME}.png]
write_delay_line_pin_map [file join $report_dir ${DESIGN_NAME}_pin_map.svg]
