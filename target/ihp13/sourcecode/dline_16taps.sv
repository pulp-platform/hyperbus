// Copyright 2026 ETH Zurich and University of Bologna.
// Solderpad Hardware License, Version 0.51, see LICENSE for details.
// SPDX-License-Identifier: SHL-0.51

module dline_16taps (
  input  logic fwd_i,
  input  logic ret_i,
  input  logic [15:0] sel_i,
  output logic fwd_o,
  output logic ret_o
);
  logic [14:0] dline_fwd;
  logic [14:0] dline_ret;

  for (genvar i = 0; i < 16; i++) begin : gen_dline_cells
    if (i == 0) begin : gen_first_cell
      (* dont_touch, ungroup = "false" *)
      dline_cell #(
        .USE_ALT ( (i % 2) == 0 )
      ) i_dly_cell (
        .fwd_i ( fwd_i        ),
        .fwd_o ( dline_fwd[i] ),
        .ret_i ( dline_ret[i] ),
        .ret_o ( ret_o        ),
        .sel_i ( sel_i[i]     )
      );
    end else if (i == 15) begin : gen_last_cell
      (* dont_touch, ungroup = "false" *)
      dline_cell #(
        .USE_ALT ( (i % 2) == 0 )
      ) i_dly_cell (
        .fwd_i ( dline_fwd[i-1] ),
        .fwd_o ( fwd_o          ),
        .ret_i ( ret_i          ),
        .ret_o ( dline_ret[i-1] ),
        .sel_i ( sel_i[i]       )
      );
    end else begin : gen_middle_cell
      (* dont_touch, ungroup = "false" *)
      dline_cell #(
        .USE_ALT ( (i % 2) == 0 )
      ) i_dly_cell (
        .fwd_i ( dline_fwd[i-1] ),
        .fwd_o ( dline_fwd[i]   ),
        .ret_i ( dline_ret[i]   ),
        .ret_o ( dline_ret[i-1] ),
        .sel_i ( sel_i[i]       )
      );
    end
  end

endmodule
