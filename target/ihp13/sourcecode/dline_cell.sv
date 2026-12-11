// Copyright 2026 ETH Zurich and University of Bologna.
// Solderpad Hardware License, Version 0.51, see LICENSE for details.
// SPDX-License-Identifier: SHL-0.51
//
// One fine cell of the delay line. Enabled cells pass the forward signal on;
// the first disabled cell turns it around into the return chain.
// Tap polarity alternates (even: NOR2/OAI21, odd: NAND2/AOI21) to keep tap
// spacing at 70-100 ps. The select inverter stays local to avoid long routes.

module dline_cell #(
  parameter bit USE_ALT = 1'b0
) (
  input  logic fwd_i,
  input  logic ret_i,
  input  logic sel_i,
  output logic fwd_o,
  output logic ret_o
);
  (* keep, dont_touch = "true" *)
  logic fwd_mux;
  (* keep, dont_touch = "true" *)
  logic sel_n;

  (* keep, dont_touch = "true" *)
  INVX1 i_sel_inv (
    .A ( sel_i ),
    .Y ( sel_n )
  );

  assign fwd_o = fwd_mux;

  if (USE_ALT) begin : gen_alt_cell
    // Even-tap inverting form:
    // fwd_o = ~(fwd_i | ~sel_i)
    // ret_o = ~ret_i | (~sel_i & ~fwd_i)
    (* keep, dont_touch = "true" *)
    NOR2X2 i_fwd_gate (
      .A ( fwd_i   ),
      .B ( sel_n   ),
      .Y ( fwd_mux )
    );

    (* keep, dont_touch = "true" *)
    OAI21X2 i_ret_gate (
      .A ( sel_i ),
      .B ( fwd_i ),
      .C ( ret_i ),
      .Y ( ret_o )
    );
  end else begin : gen_default_cell
    // Odd-tap inverting form:
    // fwd_o = ~(sel_i & fwd_i)
    // ret_o = ~(ret_i | (fwd_i & ~sel_i))
    (* keep, dont_touch = "true" *)
    NAND2X2 i_fwd_gate (
      .A ( sel_i   ),
      .B ( fwd_i   ),
      .Y ( fwd_mux )
    );

    (* keep, dont_touch = "true" *)
    AOI21X2 i_ret_gate (
      .A ( fwd_i ),
      .B ( sel_n ),
      .C ( ret_i ),
      .Y ( ret_o )
    );
  end

endmodule
