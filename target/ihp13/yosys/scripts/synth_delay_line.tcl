# Copyright 2026 ETH Zurich and University of Bologna.
# Solderpad Hardware License, Version 0.51, see LICENSE for details.
# SPDX-License-Identifier: SHL-0.51

yosys -import

set root [expr {[info exists ::env(HYPERBUS_ROOT)] ? $::env(HYPERBUS_ROOT) : [file normalize [file join [file dirname [info script]] ../../../..]]}]
set ez130 [expr {[info exists ::env(EZ130_ROOT)] ? $::env(EZ130_ROOT) : "/foss/pdks/ihp-sg13g2/libs.ref/ez130_8t"}]
file mkdir [file join $root target ihp13 yosys out]
set src_dir [file join $root target ihp13 sourcecode]
set out_dir [file join $root target ihp13 yosys out]
set liberty [file join $ez130 lib ez130_8t_tt_1p20v_25c.lib.gz]

read_liberty -lib -ignore_miss_func $liberty
plugin -i slang
read_slang --top hyperbus_delay \
  [file join $src_dir dline_cell.sv] \
  [file join $src_dir dline_16taps.sv] \
  [file join $src_dir hyperbus_delay.sv]

hierarchy -check -top hyperbus_delay
yosys proc
flatten
opt
techmap
opt
abc -liberty $liberty
hilomap -hicell TIEHI Y -locell TIELO Y
clean

stat -liberty $liberty
write_verilog -noattr -noexpr -nohex \
  [file join $out_dir hyperbus_delay.v]
