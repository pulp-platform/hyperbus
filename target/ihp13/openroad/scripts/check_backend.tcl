# Copyright 2026 ETH Zurich and University of Bologna.
# Solderpad Hardware License, Version 0.51, see LICENSE for details.
# SPDX-License-Identifier: SHL-0.51
# Start a new OpenROAD process for each RWDS_DUTY; never overlay clock graphs.

proc env_default {name default} {
  if {[info exists ::env($name)] && $::env($name) ne ""} {
    return $::env($name)
  }
  return $default
}

set script_dir [file dirname [file normalize [info script]]]
set target_dir [file normalize [file join $script_dir ../..]]
set tech_dir [env_default EZ130_ROOT \
  /foss/pdks/ihp-sg13g2/libs.ref/ez130_8t]
set delay_dir [env_default BACKEND_DELAY_DIR [file join $target_dir openroad out delay_line]]
set backend_db [env_default BACKEND_DB \
  [file join $target_dir openroad out backend hyperbus_backend_macro.odb]]
set duty [env_default RWDS_DUTY 0.45]
set report_dir [env_default BACKEND_REPORT_DIR \
  [file join $target_dir openroad reports backend duty_$duty]]
file mkdir $report_dir
set_thread_count 2
read_liberty [file join $tech_dir lib ez130_8t_tt_1p20v_25c.lib.gz]
read_liberty [file join $delay_dir hyperbus_delay_early.lib]
read_liberty [file join $delay_dir hyperbus_delay_late.lib]
define_scene tt -liberty_min [list [file join $tech_dir lib ez130_8t_tt_1p20v_25c.lib.gz] [file join $delay_dir hyperbus_delay_early.lib]] -liberty_max [list [file join $tech_dir lib ez130_8t_tt_1p20v_25c.lib.gz] [file join $delay_dir hyperbus_delay_late.lib]]
read_lef -tech [file join $tech_dir lef ez130_sg13cmos5l_tech.lef]
read_lef [file join $tech_dir lef ez130_8t.lef]
read_lef [file join $delay_dir hyperbus_delay.lef]
read_db $backend_db
read_sdc [file join $script_dir .. src backend.sdc]
set_propagated_clock [get_clocks {
  clk_sys clk_hyper_tx_* clk_hyper_ck_* clk_rwds_edge_*
  clk_rwds_capture_* clk_rwds_sample_*
}]
set_wire_rc -signal -layer Metal3
set_wire_rc -clock -layer Metal3
estimate_parasitics -global_routing
source [file join $script_dir backend_reports.tcl]
puts "BACKEND_TIMING_SCENARIO: RWDS_DUTY=$duty DB=$backend_db"
