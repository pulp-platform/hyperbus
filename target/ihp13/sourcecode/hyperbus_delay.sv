// Copyright 2026 ETH Zurich and University of Bologna.
// Solderpad Hardware License, Version 0.51, see LICENSE for details.
// SPDX-License-Identifier: SHL-0.51
//
// Delay line with 16 physical fine taps, a post-fine LSB trim and three coarse
// chains. delay_i[4:1] selects the turn-around tap; delay_i[0] adds a BUFX3
// through a MUXI2X1, giving 32 fine codes.

(* ungroup = "false" *)
module hyperbus_delay (
  input  logic       in_i,
  input  logic [7:0] delay_i,
  output logic       out_o
);

  localparam int unsigned CoarseLines = 3;
  localparam int unsigned CoarseCells = 20;

  logic dline_out;
  logic dline_out_lsb_dly;
  logic dline_out_noninv;
  logic dline_end_fwd;
  logic dline_ret_mux0;
  logic dline_ret_mux1;
  logic dline_coarse_out;
  logic bypass_coarse;
  logic [3:0] delay_fine;
  logic [2:0] delay_coarse;
  logic [15:0] dline_ctrl;
  logic [0:CoarseLines-1][CoarseCells:0] coarse_nets;
  logic [CoarseLines:0] coarse_taps;

  assign delay_fine   = delay_i[4:1];
  assign delay_coarse = delay_i[7:5];

  always_comb begin : gen_dline_ctrl
    dline_ctrl = '0;
    for (int unsigned i = 0; i < 16; i++) begin
      if (i < delay_fine) begin
        dline_ctrl[i] = 1'b1;
      end
    end
  end

  (* ungroup = "false" *)
  dline_16taps i_dline_16taps (
    .sel_i  ( dline_ctrl    ),
    .fwd_i  ( in_i          ),
    .fwd_o  ( dline_end_fwd ),
    .ret_i  ( 1'b0          ),
    .ret_o  ( dline_out     )
  );

  // The fine line returns inverted. The optional buffer supplies the fine LSB.
  (* keep, dont_touch = "true" *)
  BUFX3 i_fine_lsb_buf (
    .A ( dline_out         ),
    .Y ( dline_out_lsb_dly )
  );

  (* keep, dont_touch = "true" *)
  MUXI2X1 i_fine_lsb_mux (
    .S0 ( delay_i[0]        ),
    .A0 ( dline_out         ),
    .A1 ( dline_out_lsb_dly ),
    .Y  ( dline_out_noninv  )
  );

  // The original IHP implementation exposes four coarse settings. delay_i[7]
  // remains reserved for a future technology implementation.
  assign bypass_coarse = (delay_coarse[1:0] == '0);
  assign coarse_taps[0] = bypass_coarse ? 1'b0 : dline_out_noninv;

  for (genvar line = 0; line < CoarseLines; line++) begin : gen_coarse_lines
    assign coarse_nets[line][0] =
      (line == 0) ? coarse_taps[0] : coarse_nets[line-1][CoarseCells];

    for (genvar cell_idx = 0; cell_idx < CoarseCells; cell_idx++) begin : gen_coarse_cells
      (* keep, dont_touch = "true" *)
      DLY1X2 i_coarse_dly (
        .A ( coarse_nets[line][cell_idx]   ),
        .Y ( coarse_nets[line][cell_idx+1] )
      );
    end

    assign coarse_taps[line+1] = coarse_nets[line][CoarseCells];
  end

  (* keep, dont_touch = "true" *)
  MUX2X1 coarse_mux_lo (
    .S0 ( delay_coarse[0] ),
    .A0 ( coarse_taps[0]  ),
    .A1 ( coarse_taps[1]  ),
    .Y  ( dline_ret_mux0  )
  );

  (* keep, dont_touch = "true" *)
  MUX2X1 coarse_mux_hi (
    .S0 ( delay_coarse[0] ),
    .A0 ( coarse_taps[2]  ),
    .A1 ( coarse_taps[3]  ),
    .Y  ( dline_ret_mux1  )
  );

  (* keep, dont_touch = "true" *)
  MUX2X1 coarse_mux_sel (
    .S0 ( delay_coarse[1] ),
    .A0 ( dline_ret_mux0  ),
    .A1 ( dline_ret_mux1  ),
    .Y  ( dline_coarse_out )
  );

  (* keep, dont_touch = "true" *)
  MUX2X2 i_coarse_mux (
    .S0 ( bypass_coarse    ),
    .A0 ( dline_coarse_out ),
    .A1 ( dline_out_noninv ),
    .Y  ( out_o            )
  );

endmodule
