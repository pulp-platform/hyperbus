# Copyright 2026 ETH Zurich and University of Bologna.
# Solderpad Hardware License, Version 0.51, see LICENSE for details.
# SPDX-License-Identifier: SHL-0.51

yosys -import

set root [expr {[info exists ::env(HYPERBUS_ROOT)] ? $::env(HYPERBUS_ROOT) : [file normalize [file join [file dirname [info script]] ../../../..]]}]
set ez130 [expr {[info exists ::env(EZ130_ROOT)] ? $::env(EZ130_ROOT) : "/foss/pdks/ihp-sg13g2/libs.ref/ez130_8t"}]
file mkdir [file join $root target ihp13 yosys out]
set target_dir [file join $root target ihp13]
set out_dir [file join $target_dir yosys out]
set flist [file join $target_dir yosys build backend.flist]
set liberty [file join $ez130 lib ez130_8t_tt_1p20v_25c.lib.gz]
set delay_liberty [file join $target_dir openroad out delay_line hyperbus_delay.lib]

plugin -i slang
read_liberty -lib -ignore_miss_func $liberty
read_liberty -lib $delay_liberty
yosys read_slang --best-effort-hierarchy --top hyperbus_backend_macro -f $flist

hierarchy -check -top hyperbus_backend_macro
synth -top hyperbus_backend_macro -noabc
dfflibmap -liberty $liberty
# Leave margin for clock-to-Q, setup, uncertainty, and routed interconnect at
# the 5 ns backend clock target.
abc -D 3000 -liberty $liberty
hilomap -hicell TIEHI Y -locell TIELO Y
clean

stat -liberty $liberty
write_verilog -noattr -noexpr -nohex \
  [file join $out_dir hyperbus_backend_macro.v]
