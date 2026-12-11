# Copyright 2026 ETH Zurich and University of Bologna.
# Solderpad Hardware License, Version 0.51, see LICENSE for details.
# SPDX-License-Identifier: SHL-0.51

proc require_objects {name objects} {
  if {[llength $objects] == 0} {
    error "Constraint collection '$name' is empty"
  }
  return $objects
}

source [file join [file dirname [info script]] timing_codes.tcl]
set clk_period $hyperbus_clk_period
set io_delay [expr {$clk_period / 3.0}]
set half_period [expr {0.5 * $clk_period}]
set quarter_period [expr {0.25 * $clk_period}]
set rwds_duty [expr {[info exists ::env(RWDS_DUTY)] ? $::env(RWDS_DUTY) : 0.45}]
if {$rwds_duty != 0.45 && $rwds_duty != 0.55} {
  error "RWDS_DUTY must be 0.45 or 0.55; run each in a fresh process"
}
set rwds_fall [expr {$rwds_duty * $clk_period}]
# Fastest standardized HyperBus mode: tDSS/tDSH = +/-0.4 ns at 200 MHz.
# Operation above 200 MHz requires a memory with a device-specific guarantee.
set hyper_dq_skew 0.40
set hyper_data_setup 0.55
set hyper_data_hold 0.55
set hyper_oe_setup 0.55
set setup_uncertainty 0.05
# The external/opposite-edge margin covers calibrated delay-tap residue and
# duty-cycle distortion. Same-edge internal paths share source jitter, so
# propagated clocks plus a smaller residual margin cover differential skew.
set hold_uncertainty 0.05
set same_edge_hold_uncertainty 0.02
set reset_path_budget [expr {$quarter_period + $half_period}]

create_clock -name clk_sys -period $clk_period [get_ports clk_i]
set_clock_uncertainty -setup $setup_uncertainty [get_clocks clk_sys]
set_clock_uncertainty -hold $same_edge_hold_uncertainty [get_clocks clk_sys]
set_clock_transition 0.05 [get_clocks clk_sys]

set_case_analysis 0 [get_ports test_mode_i]
foreach phy {0 1} {
  foreach role {tx rx} code [list $hyperbus_tx_delay_code $hyperbus_rx_delay_code] {
    if {$role eq "tx"} {
      set delay_cell [format {*gen_tx_clk_delay[%d]*i_delay_tx_clk_90} $phy]
    } else {
      set delay_cell [format {*gen_phy[%d]*i_delay_rx_rwds_90} $phy]
    }
    for {set bit 0} {$bit < 8} {incr bit} {
      set delay_pin [require_objects ${role}_delay_${phy}_$bit \
        [get_pins -hierarchical [format {%s/delay_i[%d]} $delay_cell $bit]]]
      set_case_analysis [expr {($code >> $bit) & 1}] $delay_pin
    }
  }
}
set_input_delay -max $quarter_period -clock clk_sys [get_ports rst_ni]
set_input_delay -min 0.0 -clock clk_sys [get_ports rst_ni]
set_input_delay -max 0.0 -clock clk_sys [get_ports test_mode_i]
set_input_delay -min 0.0 -clock clk_sys [get_ports test_mode_i]
set_input_transition 0.05 [get_ports {rst_ni test_mode_i}]

# Input/output setup budgets leave one third-cycle for combinational ready.
# Host input hold is characterized after implementation, not repaired to zero.
set sys_inputs [get_ports {
  cfg_apply_i* cfg_apply_valid_i req_i*
}]
set sys_outputs [get_ports {
  cfg_apply_ready_o busy_o rsp_o*
}]
set_input_delay -max $io_delay -clock clk_sys $sys_inputs
set_output_delay -max $io_delay -clock clk_sys $sys_outputs
set_output_delay -min 0.0 -clock clk_sys $sys_outputs
set_input_transition 0.05 $sys_inputs
set_load 0.01 $sys_outputs

set hyper_clock_outputs [get_ports {hyper_ck_o* hyper_ck_no*}]
foreach phy {0 1} {
  set tx_delay_out [require_objects tx_delay_out_$phy [get_pins -hierarchical \
    [format {*gen_tx_clk_delay[%d]*i_tx_clk_delay*i_delay_tx_clk_90/out_o} $phy]]]
  create_generated_clock -name clk_hyper_tx_$phy \
    -source [get_ports clk_i] -master_clock clk_sys -divide_by 1 $tx_delay_out
  set_clock_uncertainty -setup $setup_uncertainty [get_clocks clk_hyper_tx_$phy]
  set_clock_uncertainty -hold $same_edge_hold_uncertainty [get_clocks clk_hyper_tx_$phy]
  set_clock_transition 0.05 [get_clocks clk_hyper_tx_$phy]
  set ck_p_port [require_objects ck_p_port_$phy \
    [get_ports [format {hyper_ck_o[%d]} $phy]]]
  set ck_n_port [require_objects ck_n_port_$phy \
    [get_ports [format {hyper_ck_no[%d]} $phy]]]
  create_generated_clock -name clk_hyper_ck_p_$phy \
    -source $tx_delay_out -master_clock clk_hyper_tx_$phy \
    -divide_by 1 $ck_p_port
  create_generated_clock -name clk_hyper_ck_n_$phy \
    -source $tx_delay_out -master_clock clk_hyper_tx_$phy \
    -divide_by 1 -invert $ck_n_port
  set_clock_uncertainty -setup $setup_uncertainty \
    -from [get_clocks clk_sys] -to [get_clocks clk_hyper_ck_p_$phy]
  set_clock_uncertainty -hold $hold_uncertainty \
    -from [get_clocks clk_sys] -to [get_clocks clk_hyper_ck_p_$phy]
  set_clock_uncertainty -setup $setup_uncertainty \
    -from [get_clocks clk_sys] -to [get_clocks clk_hyper_ck_n_$phy]
  set_clock_uncertainty -hold $hold_uncertainty \
    -from [get_clocks clk_sys] -to [get_clocks clk_hyper_ck_n_$phy]
}

# HyperBus output timing. DQ and RWDS are launched on both system-clock edges;
# the delay-line phase shift centers outgoing CK in the data eye.
set hyper_data_outputs {}
set hyper_oe_outputs [get_ports {hyper_dq_oe_o* hyper_rwds_oe_o*}]
set hyper_dq_oe_outputs [get_ports {hyper_dq_oe_o*}]
set hyper_cs_outputs [get_ports {hyper_cs_no*}]
set num_phys [llength [get_ports {hyper_ck_o*}]]
set num_chip_selects [llength $hyper_cs_outputs]
if {$num_phys == 0 || $num_chip_selects == 0 ||
    ($num_chip_selects % $num_phys) != 0} {
  error "Chip-select count must be a nonzero multiple of the PHY count"
}
set chips_per_phy [expr {$num_chip_selects / $num_phys}]

# The extra period makes setup use the delayed CK edge corresponding to the
# current system-clock launch edge.
set tx_p_output_delay [expr {$clk_period + $hyper_data_setup}]
for {set phy 0} {$phy < $num_phys} {incr phy} {
  set phy_data_outputs [list \
    [get_ports [format {hyper_rwds_o[%d]} $phy]]]
  for {set bit 0} {$bit < 8} {incr bit} {
    lappend phy_data_outputs [get_ports \
      [format {hyper_dq_o[%d]} [expr {$phy * 8 + $bit}]]]
  }
  set hyper_data_outputs [concat $hyper_data_outputs $phy_data_outputs]
  set_output_delay -max $tx_p_output_delay \
    -clock clk_hyper_ck_p_$phy $phy_data_outputs
  set_output_delay -min -$hyper_data_hold \
    -clock clk_hyper_ck_p_$phy $phy_data_outputs
  set_output_delay -max $hyper_data_setup \
    -clock clk_hyper_ck_p_$phy -clock_fall -add_delay $phy_data_outputs
  set_output_delay -min -$hyper_data_hold \
    -clock clk_hyper_ck_p_$phy -clock_fall -add_delay $phy_data_outputs
}

set ddr_mux_cells [require_objects ddr_mux_cells [get_cells -hierarchical {
  *i_trx*gen_ddr_tx_data*i_ddr_tx_data*i_ddrmux*i_mux
  *i_trx*i_ddr_tx_rwds*i_ddrmux*i_mux
}]]
set ddr_mux_q0_inputs [require_objects ddr_mux_q0_inputs \
  [get_pins -of_objects $ddr_mux_cells -filter {name == A1}]]
set ddr_mux_q1_inputs [require_objects ddr_mux_q1_inputs \
  [get_pins -of_objects $ddr_mux_cells -filter {name == A0}]]
set ddr_mux_selects [require_objects ddr_mux_selects \
  [get_pins -of_objects $ddr_mux_cells -filter {name == S0}]]
set_sense -type clock -stop_propagation $ddr_mux_selects

# q0 drives the CK-high beat; q1 drives the CK-low beat. Reference each data
# path to the matching pad-facing differential clock edge.
set_false_path -setup -from [get_clocks clk_sys] \
  -fall_to [get_clocks clk_hyper_ck_p_*] -through $ddr_mux_q0_inputs
set_false_path -setup -from [get_clocks clk_sys] \
  -rise_to [get_clocks clk_hyper_ck_p_*] -through $ddr_mux_q1_inputs
set_false_path -hold -from [get_clocks clk_sys] \
  -rise_to [get_clocks clk_hyper_ck_p_*] -through $ddr_mux_q0_inputs
set_false_path -hold -from [get_clocks clk_sys] \
  -rise_to [get_clocks clk_hyper_ck_p_*] -through $ddr_mux_q1_inputs

# Rising select launches the CK-high beat; falling select launches CK-low.
# Hold checks use the preceding opposite edge.
set_false_path -setup -rise_from [get_clocks clk_sys] \
  -fall_to [get_clocks clk_hyper_ck_p_*] -through $ddr_mux_selects
set_false_path -setup -fall_from [get_clocks clk_sys] \
  -rise_to [get_clocks clk_hyper_ck_p_*] -through $ddr_mux_selects
set_multicycle_path -setup 0 -end -fall_from [get_clocks clk_sys] \
  -fall_to [get_clocks clk_hyper_ck_p_*] -through $ddr_mux_selects
set_false_path -hold -rise_from [get_clocks clk_sys] \
  -rise_to [get_clocks clk_hyper_ck_p_*] -through $ddr_mux_selects
set_false_path -hold -fall_from [get_clocks clk_sys] \
  -fall_to [get_clocks clk_hyper_ck_p_*] -through $ddr_mux_selects

for {set phy 0} {$phy < $num_phys} {incr phy} {
  set phy_oe_outputs [get_ports [list \
    [format {hyper_dq_oe_o[%d]} $phy] \
    [format {hyper_rwds_oe_o[%d]} $phy]]]
  set phy_cs_outputs {}
  for {set chip 0} {$chip < $chips_per_phy} {incr chip} {
    lappend phy_cs_outputs [get_ports \
      [format {hyper_cs_no[%d]} [expr {$phy * $chips_per_phy + $chip}]]]
  }
  set_output_delay -max $hyper_oe_setup \
    -clock clk_hyper_ck_p_$phy $phy_oe_outputs
  # Release must follow the final CK fall and precede the next-cycle read window.
  set_output_delay -min -$hyper_data_hold -fall \
    -clock clk_hyper_ck_p_$phy -clock_fall -add_delay $phy_oe_outputs
  # CS skew leashes do not prove the memory's tCSS/tCSH protocol requirements.
  set_output_delay -max [expr {$half_period - 0.60}] \
    -clock clk_hyper_ck_p_$phy $phy_cs_outputs
  set_output_delay -min 0.60 \
    -clock clk_hyper_ck_p_$phy $phy_cs_outputs
}
set_load 0.01 [concat $hyper_data_outputs $hyper_oe_outputs \
  $hyper_cs_outputs $hyper_clock_outputs]

# Asynchronous reset assertion disables DQ independently of the CK phase.
set_max_delay $reset_path_budget -from [get_ports rst_ni] \
  -to $hyper_dq_oe_outputs -ignore_clock_latency
set_false_path -hold -from [get_ports rst_ni] -to $hyper_dq_oe_outputs
# Requests affect combinational DQ OE only in Idle, while CK is stopped.
set_false_path -setup -from [get_ports {req_i*}] -fall_to $hyper_dq_oe_outputs

# Returned RWDS is an independent source-synchronous clock for each PHY. The
# external memory launches DQ edge-aligned; the RX delay line centers capture.
foreach phy {0 1} {
  set rwds_port [require_objects rwds_port_$phy \
    [get_ports [format {hyper_rwds_i[%d]} $phy]]]
  set dq_ports {}
  for {set bit 0} {$bit < 8} {incr bit} {
    lappend dq_ports [get_ports \
      [format {hyper_dq_i[%d]} [expr {($phy * 8) + $bit}]]]
  }
  set dq_ports [require_objects dq_ports_$phy $dq_ports]
  set rx_capture [require_objects rx_capture_$phy [get_pins -hierarchical \
    [format {*gen_phy[%d]*i_rx_rwds_clk_mux*i_mux/Y} $phy]]]
  set rx_test_clk [require_objects rx_test_clk_$phy [get_pins -hierarchical \
    [format {*gen_phy[%d]*i_rx_rwds_clk_mux*i_mux/A1} $phy]]]
  set rx_sample [require_objects rx_sample_$phy [get_pins -hierarchical \
    [format {*gen_phy[%d]*i_rwds_clk_inverter*i_inv/Y} $phy]]]

  set_sense -type clock -stop_propagation \
    -clocks [get_clocks clk_sys] $rx_test_clk

  # One coherent waveform per run, including internal capture-to-sample paths.
  create_clock -name clk_rwds_edge_$phy -period $clk_period \
    -waveform [list 0.0 $rwds_fall] $rwds_port
  create_clock -name clk_rwds_data_$phy -period $clk_period \
    -waveform [list 0.0 $rwds_fall]
  create_generated_clock -name clk_rwds_capture_$phy \
    -source $rwds_port \
    -master_clock clk_rwds_edge_$phy \
    -divide_by 1 \
    $rx_capture
  create_generated_clock -name clk_rwds_sample_$phy \
    -source $rx_capture \
    -master_clock clk_rwds_capture_$phy \
    -divide_by 1 \
    -invert \
    $rx_sample

  set_clock_uncertainty -setup $setup_uncertainty \
    -from [get_clocks clk_rwds_data_$phy] \
    -to [get_clocks [list clk_rwds_capture_$phy clk_rwds_sample_$phy]]
  set_clock_uncertainty -hold $hold_uncertainty \
    -from [get_clocks clk_rwds_data_$phy] \
    -to [get_clocks [list clk_rwds_capture_$phy clk_rwds_sample_$phy]]
  foreach clock_name [list \
    clk_rwds_capture_$phy clk_rwds_sample_$phy] {
    set_clock_uncertainty -setup $setup_uncertainty \
      -from [get_clocks $clock_name] -to [get_clocks $clock_name]
    set_clock_uncertainty -hold $same_edge_hold_uncertainty \
      -from [get_clocks $clock_name] -to [get_clocks $clock_name]
  }
  set_clock_uncertainty -setup $setup_uncertainty \
    -from [get_clocks clk_rwds_capture_$phy] \
    -to [get_clocks clk_rwds_sample_$phy]
  set_clock_uncertainty -hold $hold_uncertainty \
    -from [get_clocks clk_rwds_capture_$phy] \
    -to [get_clocks clk_rwds_sample_$phy]
  set_clock_transition 0.05 \
    [get_clocks [list \
      clk_rwds_edge_$phy clk_rwds_capture_$phy clk_rwds_sample_$phy]]

  set_input_delay -max $hyper_dq_skew -clock clk_rwds_data_$phy $dq_ports
  set_input_delay -min -$hyper_dq_skew -clock clk_rwds_data_$phy $dq_ports
  set_input_delay -max $hyper_dq_skew \
    -clock clk_rwds_data_$phy -clock_fall -add_delay $dq_ports
  set_input_delay -min -$hyper_dq_skew \
    -clock clk_rwds_data_$phy -clock_fall -add_delay $dq_ports

  # Destination   setup launch       hold launch (next DDR edge)
  # capture rise  data rise at 0     data fall at duty*T
  # sample rise   data fall at duty*T data rise at T
  # MCP0 selects the same nominal edge before propagated delay-line latency.
  set_multicycle_path -setup 0 -end \
    -rise_from [get_clocks clk_rwds_data_$phy] \
    -rise_to [get_clocks clk_rwds_capture_$phy]
  set_multicycle_path -setup 0 -end \
    -fall_from [get_clocks clk_rwds_data_$phy] \
    -rise_to [get_clocks clk_rwds_sample_$phy]
  set_false_path -setup \
    -fall_from [get_clocks clk_rwds_data_$phy] \
    -rise_to [get_clocks clk_rwds_capture_$phy]
  set_false_path -hold \
    -rise_from [get_clocks clk_rwds_data_$phy] \
    -rise_to [get_clocks clk_rwds_capture_$phy]

  set_false_path -setup \
    -rise_from [get_clocks clk_rwds_data_$phy] \
    -rise_to [get_clocks clk_rwds_sample_$phy]
  set_false_path -hold \
    -fall_from [get_clocks clk_rwds_data_$phy] \
    -rise_to [get_clocks clk_rwds_sample_$phy]
}

set_input_transition 0.05 [get_ports {hyper_rwds_i* hyper_dq_i*}]

# Keep the asynchronous FIFO pointer synchronizers physically short even though
# their launch and capture clocks have no fixed phase relationship.
set rwds_sync_cells [require_objects rwds_sync_cells [get_cells -hierarchical {
  *i_rx_rwds_cdc_fifo*gen_sync*/_0_
}]]
set rwds_sync_inputs [require_objects rwds_sync_inputs \
  [get_pins -of_objects $rwds_sync_cells -filter {name == D}]]
set_max_delay $half_period -to $rwds_sync_inputs -ignore_clock_latency
set_min_delay -0.05 -to $rwds_sync_inputs -ignore_clock_latency

# Preserve at least half a cycle of metastability resolution time between the
# first and second synchronizer stages.
set rwds_stage1_cells [require_objects rwds_stage1_cells [get_cells -hierarchical {
  *i_rx_rwds_cdc_fifo*gen_sync*/_1_
}]]
set_max_delay $half_period -from $rwds_sync_cells \
  -to $rwds_stage1_cells -ignore_clock_latency

# The dual-clock FIFO data array is read only after its synchronized pointer
# indicates that the word is stable. Require the payload to settle within one
# system cycle, well before a two-stage pointer can authorize consumption.
set rwds_spill_inputs {}
foreach pin [all_registers -clock [get_clocks clk_sys] -data_pins] {
  if {[string match {*i_rx_rwds_cdc_fifo*i_dst*i_spill_register*} \
      [get_full_name $pin]]} {
    lappend rwds_spill_inputs $pin
  }
}
set rwds_spill_inputs [require_objects rwds_spill_inputs $rwds_spill_inputs]
set_max_delay $clk_period -from [get_clocks {clk_rwds_sample_*}] \
  -to $rwds_spill_inputs -ignore_clock_latency
set_false_path -hold -from [get_clocks {clk_rwds_sample_*}] \
  -to $rwds_spill_inputs

# RWDS is also sampled as a stable latency-indicator level during CA.
set_max_delay $half_period -from [get_ports {hyper_rwds_i*}] \
  -to [get_clocks clk_sys] -ignore_clock_latency
set_false_path -hold -from [get_ports {hyper_rwds_i*}] \
  -to [get_clocks clk_sys]

# RWDS-domain resets are released while the gated strobe clock is inactive.
set rwds_soft_reset_pins [require_objects rwds_soft_reset_pins \
  [all_registers -clock [get_clocks {
    clk_rwds_capture_* clk_rwds_sample_*
  }] -async_pins]]
set_max_delay $quarter_period -from [get_clocks clk_sys] \
  -to $rwds_soft_reset_pins -ignore_clock_latency
set_false_path -hold -from [get_clocks clk_sys] -to $rwds_soft_reset_pins
set_max_delay $reset_path_budget -from [get_ports rst_ni] \
  -to $rwds_soft_reset_pins -ignore_clock_latency
set_false_path -hold -from [get_ports rst_ni] -to $rwds_soft_reset_pins

# HyperBus CK is related to clk_sys and retains ordinary gating checks. RWDS
# is asynchronous, but its gate may change only while the strobe is inactive.
set hyper_ck_gate_enables [require_objects hyper_ck_gate_enables \
  [get_pins -hierarchical {
  *i_hyper_ck_gating*i_clkgate/E
}]]
set rwds_gate_enables [require_objects rwds_gate_enables \
  [get_pins -hierarchical {
  *i_rwds_in_clk_gate*i_clkgate/E
}]]
set clock_gate_enables [concat \
  $hyper_ck_gate_enables $rwds_gate_enables]
# Select the same nominal TX edge; retain native ICG setup and hold checks.
set_multicycle_path -setup 0 -end -from [get_clocks clk_sys] \
  -to $hyper_ck_gate_enables
set_max_delay $half_period -from [get_clocks clk_sys] \
  -to $rwds_gate_enables -ignore_clock_latency
set_false_path -hold -from [get_clocks clk_sys] -to $rwds_gate_enables

set_max_fanout 16 [current_design]
set_max_transition 0.80 [current_design]
set_max_capacitance 0.45 [current_design]
set_max_transition -clock_path 0.32 [get_clocks *]
