#!/usr/bin/env bash
# Copyright 2026 ETH Zurich and University of Bologna.
# Solderpad Hardware License, Version 0.51, see LICENSE for details.
# SPDX-License-Identifier: SHL-0.51

set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export EZ130_ROOT="${EZ130_ROOT:-/foss/pdks/ihp-sg13g2/libs.ref/ez130_8t}"

mkdir -p "${script_dir}/build/delay_line"
mkdir -p "${script_dir}/build/delay_line/streamout"
mkdir -p "${script_dir}/reports/delay_line"
mkdir -p "${script_dir}/out/delay_line"

cd "${script_dir}"
oseda -2026.11 openroad -no_init -exit scripts/dline_flow.tcl 2>&1 \
  | tee reports/delay_line/openroad.log

last_route_drc="$(rg 'Number of violations =' reports/delay_line/openroad.log | tail -1)"
if [[ ! -f reports/delay_line/route_drc.rpt ]] ||
    [[ ! "${last_route_drc}" =~ =[[:space:]]+0\.?$ ]] ||
    [[ -s reports/delay_line/route_drc.rpt ]]; then
  echo "Delay-line routing has DRC violations" >&2
  exit 1
fi

cp -f out/delay_line/hyperbus_delay.def \
  build/delay_line/streamout/hyperbus_delay.def

oseda -2026.11 klayout -zz \
  -rd "design_name=hyperbus_delay" \
  -rd "in_def=${script_dir}/build/delay_line/streamout/hyperbus_delay.def" \
  -rd "extra_lefs=" \
  -rd "in_files=${EZ130_ROOT}/gds/ez130_8t.gds" \
  -rd "out_file=${script_dir}/out/delay_line/hyperbus_delay.gds" \
  -rd "tech_file=${script_dir}/scripts/sg13cmos5l.lyt" \
  -rd "layer_map=${script_dir}/scripts/sg13cmos5l.map" \
  -rd "seal_file=" \
  -rd "config_file=" \
  -rd "allow_empty=" \
  -rm scripts/def2stream.py

for output in \
  hyperbus_delay.def \
  hyperbus_delay.gds \
  hyperbus_delay.lef \
  hyperbus_delay.lib \
  hyperbus_delay_early.lib \
  hyperbus_delay_late.lib \
  hyperbus_delay.odb \
  hyperbus_delay.sdc \
  hyperbus_delay.sdf \
  hyperbus_delay.stub.v \
  hyperbus_delay.v \
  hyperbus_delay_lvs.v; do
  if [[ ! -s "${script_dir}/out/delay_line/${output}" ]]; then
    echo "Delay-line delivery is missing or empty: ${output}" >&2
    exit 1
  fi
done

rm -rf "${script_dir}/build/delay_line"
rmdir "${script_dir}/build" 2>/dev/null || true
