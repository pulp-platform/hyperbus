# IHP13 hard macros

Run from the repository root, using `oseda` and the installed EZ130 library
(`EZ130_ROOT` overrides `/foss/pdks/ihp-sg13g2/libs.ref/ez130_8t`):

```sh
target/ihp13/yosys/run_delay_line.sh
target/ihp13/openroad/run_delay_line.sh
target/ihp13/yosys/run_backend.sh
target/ihp13/openroad/run_backend.sh
```

`out/delay_line/` and `out/backend/` contain LEF, GDS, functional/LVS netlists,
stubs, Liberty and SDF views; `build/` and `reports/` retain intermediates and
checks. RC and SDF delays are estimated, not extracted. Timing is TT at 1.2 V,
25 C only, not PVT signoff. The backend contains four 11-row delay macros.

Delay timing uses paired `_early.lib`/`_late.lib` tables with conditional arcs
for TX code `0x13` and RX code `0x10`, not every code or the reset setting.
The backend selects these static codes on all four delay macros; runtime
configuration must select the same codes while this timing contract applies.
The compatibility `.lib` is the late table. Generic backend Liberty export is
experimental: it is late-only and can emit invalid CK edge arcs. Use the full
backend netlist and delay models for timing until that export is qualified.

## Timing contract

The clock period is 4.348 ns (230 MHz, `timing_codes.tcl`) with 50% system-clock duty. Host input/output setup budgets
reserve `T/3` for the parent on each side. Input hold is characterized, not
buffered to zero; parent STA must meet the exported requirements. Output
minimum delay remains zero. `timing_host_input_hold.rpt` uses a zero reference
to report the natural input hold requirement separately from closure checks.
Functional timing assumes
`test_mode_i=0`, calibrated TX/RX delays and 45%-55% returned-RWDS duty;
both coherent RWDS scenarios run in fresh OpenROAD processes. Above 200 MHz,
the selected memory must provide device-specific timing guarantees.

Set `csn_to_ck_cycles >= 1` and configure tCSS, tCSH, tCSHI and turnaround for
the selected memory. CS constraints bound skew, not those protocol intervals.
Recovery at most three can assert DQ OE before the old CS rises on a read
restart; software must prevent contention. Require `t_latency_access >= 3`
and matching memory latency: after final CA launch `F`, read DQ must not drive
before `F + 2*T + minimum_CK_delay - 0.40 ns`. OE release must follow final
CK fall by 0.55 ns and precede that next-cycle CK rise by 0.55 ns, plus 0.05 ns
uncertainty. OE assertion has a full-cycle lead. Include pad/package/board
delays in these budgets. These are macro constraints, not board-level signoff.

Reset release is characterized 0..`T/4` after rising `clk_i` (0..1.09 ns at
230 MHz). Keep RWDS inactive during reset release and gate/reset changes.
The RWDS latency indicator must be stable from `S-T/2` through `S+H`, where
`S` is its programmed sample and `H = launch_phase - slack` in
`timing_rwds_latency_hold.rpt`. These protocol conditions are not Liberty arcs.
