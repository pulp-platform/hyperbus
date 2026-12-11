// Copyright 2026 ETH Zurich and University of Bologna.
// Solderpad Hardware License, Version 0.51, see LICENSE for details.
// SPDX-License-Identifier: SHL-0.51

`include "hyperbus/typedef.svh"

package hyperbus_backend_macro_pkg;

  localparam int unsigned NumPhys = 2;

  `HYPERBUS_TYPEDEF_LINK_ALL_CT(hyper_link, NumPhys)

endpackage

module hyperbus_backend_macro
    import hyperbus_backend_macro_pkg::*;
(
  input  logic                              clk_i,
  input  logic                              rst_ni,
  input  logic                              test_mode_i,

  input  hyperbus_pkg::phy_cfg_t            cfg_apply_i,
  input  logic                              cfg_apply_valid_i,
  output logic                              cfg_apply_ready_o,
  output logic                              busy_o,

  input  hyper_link_req_t                   req_i,
  output hyper_link_rsp_t                   rsp_o,

  output logic [NumPhys-1:0][hyperbus_pkg::HyperNumChips-1:0] hyper_cs_no,
  output logic [NumPhys-1:0]                hyper_ck_o,
  output logic [NumPhys-1:0]                hyper_ck_no,
  output logic [NumPhys-1:0]                hyper_rwds_o,
  input  logic [NumPhys-1:0]                hyper_rwds_i,
  output logic [NumPhys-1:0]                hyper_rwds_oe_o,
  input  logic [NumPhys-1:0][7:0]           hyper_dq_i,
  output logic [NumPhys-1:0][7:0]           hyper_dq_o,
  output logic [NumPhys-1:0]                hyper_dq_oe_o
);

  hyperbus_backend #(
    .NumPhys     ( NumPhys         ),
    .hyper_rx_t  ( hyper_link_rx_t ),
    .hyper_tx_t  ( hyper_link_tx_t ),
    .hyper_req_t ( hyper_link_req_t ),
    .hyper_rsp_t ( hyper_link_rsp_t )
  ) i_backend (
    .clk_i,
    .rst_ni,
    .test_mode_i,
    .cfg_apply_i,
    .cfg_apply_valid_i,
    .cfg_apply_ready_o,
    .busy_o,
    .req_i,
    .rsp_o,
    .hyper_cs_no,
    .hyper_ck_o,
    .hyper_ck_no,
    .hyper_rwds_o,
    .hyper_rwds_i,
    .hyper_rwds_oe_o,
    .hyper_dq_i,
    .hyper_dq_o,
    .hyper_dq_oe_o
  );

endmodule
