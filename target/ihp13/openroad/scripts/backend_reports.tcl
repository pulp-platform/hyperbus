# Copyright 2026 ETH Zurich and University of Bologna.
# Solderpad Hardware License, Version 0.51, see LICENSE for details.
# SPDX-License-Identifier: SHL-0.51
# Report the current coherent RWDS duty scenario without modifying the design.

report_clock_properties > [file join $report_dir clocks.rpt]
report_check_types \
  -max_slew -max_capacitance -max_fanout \
  -min_pulse_width -min_period -max_skew -violators \
  > [file join $report_dir design_rules.rpt]
foreach check {
  no_input_delay no_output_delay multiple_clock no_clock
  unconstrained_endpoints loops generated_clocks
} {
  check_setup -$check -verbose \
    > [file join $report_dir check_${check}.rpt]
}

report_checks -path_delay max -endpoint_path_count 100 \
  -format full_clock_expanded \
  > [file join $report_dir timing_setup.rpt]
report_checks -path_delay min -endpoint_path_count 100 \
  -format full_clock_expanded \
  > [file join $report_dir timing_hold.rpt]
report_clock_skew > [file join $report_dir clock_skew.rpt]
report_design_area > [file join $report_dir area.rpt]

report_checks -path_delay max \
  -to [get_ports {hyper_dq_o* hyper_rwds_o*}] \
  -endpoint_path_count 40 -format full_clock_expanded \
  > [file join $report_dir timing_tx_data_setup.rpt]
report_checks -path_delay min \
  -to [get_ports {hyper_dq_o* hyper_rwds_o*}] \
  -endpoint_path_count 40 -format full_clock_expanded \
  > [file join $report_dir timing_tx_data_hold.rpt]
report_checks -path_delay max \
  -to [get_ports {
    hyper_dq_oe_o* hyper_rwds_oe_o* hyper_cs_no*
  }] -endpoint_path_count 40 -format full_clock_expanded \
  > [file join $report_dir timing_tx_control.rpt]
report_checks -path_delay min \
  -to [get_ports {
    hyper_dq_oe_o* hyper_rwds_oe_o* hyper_cs_no*
  }] -endpoint_path_count 40 -format full_clock_expanded \
  >> [file join $report_dir timing_tx_control.rpt]
report_checks -path_delay max -to $hyper_oe_outputs \
  -endpoint_path_count 8 -unique_paths_to_endpoint \
  -format full_clock_expanded \
  > [file join $report_dir timing_tx_oe.rpt]
report_checks -path_delay min -fall_to $hyper_oe_outputs \
  -endpoint_path_count 8 -unique_paths_to_endpoint \
  -format full_clock_expanded \
  >> [file join $report_dir timing_tx_oe.rpt]
report_checks -path_delay max -rise_to $hyper_oe_outputs \
  -endpoint_path_count 8 -unique_paths_to_endpoint \
  -format full_clock_expanded \
  > [file join $report_dir timing_tx_oe_assert.rpt]
report_checks -path_delay max -fall_to $hyper_oe_outputs \
  -endpoint_path_count 8 -unique_paths_to_endpoint \
  -format full_clock_expanded \
  > [file join $report_dir timing_tx_oe_release.rpt]
report_checks -path_delay min -fall_to $hyper_oe_outputs \
  -endpoint_path_count 8 -unique_paths_to_endpoint \
  -format full_clock_expanded \
  >> [file join $report_dir timing_tx_oe_release.rpt]
report_checks -path_delay max -fall_from [get_ports rst_ni] \
  -to $hyper_dq_oe_outputs -group_path_count 8 \
  -endpoint_path_count 2 -unique_paths_to_endpoint \
  -format full_clock_expanded \
  > [file join $report_dir timing_reset_oe.rpt]
report_checks -path_delay max -to $hyper_cs_outputs \
  -endpoint_path_count 32 -unique_paths_to_endpoint \
  -format full_clock_expanded \
  > [file join $report_dir timing_tx_cs.rpt]
report_checks -path_delay min -to $hyper_cs_outputs \
  -endpoint_path_count 32 -unique_paths_to_endpoint \
  -format full_clock_expanded \
  >> [file join $report_dir timing_tx_cs.rpt]

foreach class {q0 q1} {
  if {$class eq "q0"} {
    set class_pins $ddr_mux_q0_inputs
  } else {
    set class_pins $ddr_mux_q1_inputs
  }
  set report_path [file join $report_dir timing_tx_${class}.rpt]
  report_checks -path_delay max -through $class_pins \
    -endpoint_path_count 40 \
    -format full_clock_expanded > $report_path
  report_checks -path_delay min -through $class_pins \
    -endpoint_path_count 40 -format full_clock_expanded >> $report_path
}
report_checks -path_delay max -rise_through $ddr_mux_selects \
  -endpoint_path_count 40 -format full_clock_expanded \
  > [file join $report_dir timing_tx_select_rise_setup.rpt]
report_checks -path_delay max -fall_through $ddr_mux_selects \
  -endpoint_path_count 40 -format full_clock_expanded \
  > [file join $report_dir timing_tx_select_fall_setup.rpt]
report_checks -path_delay min -rise_through $ddr_mux_selects \
  -endpoint_path_count 40 -format full_clock_expanded \
  > [file join $report_dir timing_tx_select_rise_hold.rpt]
report_checks -path_delay min -fall_through $ddr_mux_selects \
  -endpoint_path_count 40 -format full_clock_expanded \
  > [file join $report_dir timing_tx_select_fall_hold.rpt]

set rwds_sync_stage0 [require_objects rwds_sync_stage0 [get_cells -hierarchical {
  *i_rx_rwds_cdc_fifo*gen_sync*/_0_
}]]
set rwds_sync_stage0_inputs [require_objects rwds_sync_stage0_inputs \
  [get_pins -of_objects $rwds_sync_stage0 -filter {name == D}]]
report_checks -path_delay max -to $rwds_sync_stage0_inputs \
  -endpoint_path_count 40 -format full_clock_expanded \
  > [file join $report_dir timing_cdc_sync.rpt]
report_checks -path_delay min -to $rwds_sync_stage0_inputs \
  -endpoint_path_count 40 -format full_clock_expanded \
  >> [file join $report_dir timing_cdc_sync.rpt]
report_checks -path_delay max -from [get_clocks clk_rwds_sample_*] \
  -to $rwds_spill_inputs \
  -group_path_count 1000 -endpoint_path_count 1 -unique_paths_to_endpoint \
  -format full_clock_expanded \
  > [file join $report_dir timing_cdc_payload.rpt]

set rwds_sync_stage1 [require_objects rwds_sync_stage1 [get_cells -hierarchical {
  *i_rx_rwds_cdc_fifo*gen_sync*/_1_
}]]
set rwds_sync_stage1_inputs [require_objects rwds_sync_stage1_inputs \
  [get_pins -of_objects $rwds_sync_stage1 -filter {name == D}]]
report_checks -path_delay max -to $rwds_sync_stage1_inputs \
  -endpoint_path_count 40 -format full_clock_expanded \
  > [file join $report_dir timing_cdc_stage1.rpt]
report_checks -path_delay min -to $rwds_sync_stage1_inputs \
  -endpoint_path_count 40 -format full_clock_expanded \
  >> [file join $report_dir timing_cdc_stage1.rpt]

set rwds_soft_reset_sources [require_objects rwds_soft_reset_sources \
  [get_fanin -flat -startpoints_only -to $rwds_gate_enables]]
report_checks -path_delay max -from [get_ports rst_ni] \
  -to $rwds_soft_reset_pins -group_path_count 1000 \
  -endpoint_path_count 1 -unique_paths_to_endpoint \
  -format full_clock_expanded \
  > [file join $report_dir timing_reset_rwds.rpt]
report_checks -path_delay max -from $rwds_soft_reset_sources \
  -to $rwds_soft_reset_pins -group_path_count 1000 \
  -endpoint_path_count 1 -unique_paths_to_endpoint \
  -format full_clock_expanded \
  > [file join $report_dir timing_soft_reset_rwds.rpt]
report_checks -path_delay max -from [get_ports hyper_rwds_i*] \
  -to [get_clocks clk_sys] -group_path_count 100 \
  -endpoint_path_count 1 -unique_paths_to_endpoint \
  -format full_clock_expanded \
  > [file join $report_dir timing_rwds_latency.rpt]
report_checks -path_delay max -from [get_ports rst_ni] \
  -endpoint_path_count 80 -format full_clock_expanded \
  > [file join $report_dir timing_reset.rpt]
report_checks -path_delay min -from [get_ports rst_ni] \
  -endpoint_path_count 80 -format full_clock_expanded \
  >> [file join $report_dir timing_reset.rpt]

report_checks -path_delay max -to $hyper_ck_gate_enables \
  -endpoint_path_count 20 -format full_clock_expanded \
  > [file join $report_dir timing_clock_gate_hyper.rpt]
report_checks -path_delay min -to $hyper_ck_gate_enables \
  -endpoint_path_count 20 -format full_clock_expanded \
  >> [file join $report_dir timing_clock_gate_hyper.rpt]
report_checks -path_delay max -to $rwds_gate_enables \
  -endpoint_path_count 20 -format full_clock_expanded \
  > [file join $report_dir timing_clock_gate_rwds.rpt]

# Report every DQ bit against both RWDS capture phases.
foreach phy {0 1} {
  foreach phase {capture sample} {
    set setup_report_path [file join $report_dir \
      [format "timing_rx_%s_%d_setup.rpt" $phase $phy]]
    set hold_report_path [file join $report_dir \
      [format "timing_rx_%s_%d_hold.rpt" $phase $phy]]
    if {$phase eq "capture"} {
      set setup_edge -rise_from
      set hold_edge -fall_from
    } else {
      set setup_edge -fall_from
      set hold_edge -rise_from
    }
    report_checks $setup_edge [get_clocks clk_rwds_data_$phy] \
      -rise_to [get_clocks clk_rwds_${phase}_$phy] \
      -path_delay max -group_path_count 128 \
      -endpoint_path_count 16 -unique_paths_to_endpoint \
      -format full_clock_expanded > $setup_report_path
    report_checks $hold_edge [get_clocks clk_rwds_data_$phy] \
      -rise_to [get_clocks clk_rwds_${phase}_$phy] \
      -path_delay min -group_path_count 128 \
      -endpoint_path_count 16 -unique_paths_to_endpoint \
      -format full_clock_expanded > $hold_report_path
  }
  report_checks -path_delay max \
    -from [get_clocks clk_rwds_capture_$phy] \
    -to [get_clocks clk_rwds_sample_$phy] \
    -endpoint_path_count 40 -format full_clock_expanded \
    > [file join $report_dir timing_rx_internal_$phy.rpt]
  report_checks -path_delay min \
    -from [get_clocks clk_rwds_capture_$phy] \
    -to [get_clocks clk_rwds_sample_$phy] \
    -endpoint_path_count 40 -format full_clock_expanded \
    >> [file join $report_dir timing_rx_internal_$phy.rpt]
}

# Characterize host hold without including it in implementation closure checks.
set_input_delay -min 0.0 -clock clk_sys $sys_inputs
report_checks -path_delay min -from $sys_inputs \
  -group_path_count 10000 -endpoint_path_count 1 \
  -format full_clock_expanded \
  > [file join $report_dir timing_host_input_hold.rpt]
unset_input_delay -min -clock clk_sys $sys_inputs

# Characterize the stable latency level separately from toggling RWDS timing.
set rwds_ports [get_ports {hyper_rwds_i*}]
unset_path_exceptions -hold -from $rwds_ports -to [get_clocks clk_sys]
report_checks -path_delay min -from $rwds_ports -to [get_clocks clk_sys] \
  -group_path_count 8 -endpoint_path_count 4 -unique_edges_to_endpoint \
  -format full_clock_expanded -digits 4 \
  > [file join $report_dir timing_rwds_latency_hold.rpt]
set_false_path -hold -from $rwds_ports -to [get_clocks clk_sys]
