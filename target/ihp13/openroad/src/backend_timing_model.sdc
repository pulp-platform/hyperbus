# Copyright 2026 ETH Zurich and University of Bologna.
# Solderpad Hardware License, Version 0.51, see LICENSE for details.
# SPDX-License-Identifier: SHL-0.51

# Zero arrival is a characterization reference, not a zero-hold guarantee.
set_input_delay -min 0.0 -clock clk_sys $sys_inputs

# Pad-facing CK clocks are interface timing references rather than macro clock
# inputs. OpenSTA otherwise emits each output clock as a self-related Liberty
# timing arc, including wrapped negative delays that some readers reject.
set pad_reference_clocks [get_clocks {
  clk_hyper_ck_p_* clk_hyper_ck_n_*
}]
if {[llength $pad_reference_clocks] != 4} {
  error "Expected four pad-facing clock references for Liberty export"
}
delete_clock $pad_reference_clocks

# Internal TX roots otherwise hide clk_i-to-CK propagation from the model.
set tx_internal_clocks [get_clocks {clk_hyper_tx_*}]
if {[llength $tx_internal_clocks] != 2} {
  error "Expected two internal TX clocks for Liberty export"
}
delete_clock $tx_internal_clocks
set_propagated_clock [get_clocks clk_sys]

# Let the port-level RWDS clocks propagate through the complete RX clock path.
# Internal generated clocks produce timing arcs related to internal pins, which
# cannot be represented at the hard-macro boundary. Virtual launch clocks are
# implementation constraints and are not part of the macro interface either.
set rx_internal_clocks [get_clocks {
  clk_rwds_capture_* clk_rwds_sample_*
}]
set rx_virtual_clocks [get_clocks {
  clk_rwds_data_*
}]
set rx_port_clocks [get_clocks {clk_rwds_edge_*}]
if {[llength $rx_internal_clocks] != 4 ||
    [llength $rx_virtual_clocks] != 2 ||
    [llength $rx_port_clocks] != 2} {
  error "Unexpected RX clock set for Liberty export"
}
delete_clock [concat $rx_internal_clocks $rx_virtual_clocks]
set_propagated_clock $rx_port_clocks

# write_timing_model maps asynchronous recovery/removal checks to ordinary
# setup/hold arcs. Omit those misleading arcs; reset release is part of the
# integration SDC contract. The combinational reset-output paths remain.
set reset_async_pins [all_registers -async_pins]
if {[llength $reset_async_pins] == 0} {
  error "No asynchronous reset pins found for Liberty export"
}
set_false_path -from [get_ports rst_ni] -to $reset_async_pins
