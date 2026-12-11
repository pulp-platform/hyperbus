#!/usr/bin/env bash
# Copyright 2026 ETH Zurich and University of Bologna.
# Solderpad Hardware License, Version 0.51, see LICENSE for details.
# SPDX-License-Identifier: SHL-0.51

set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export HYPERBUS_ROOT="$(cd "${script_dir}/../../.." && pwd)"
export EZ130_ROOT="${EZ130_ROOT:-/foss/pdks/ihp-sg13g2/libs.ref/ez130_8t}"
export OSEDA_VERSION="${OSEDA_VERSION:-2026.11}"
BENDER="${BENDER:-bender-0.31.0}"

mkdir -p "${script_dir}/build"
mkdir -p "${script_dir}/out"

cd "${HYPERBUS_ROOT}"
"${BENDER}" script flist-plus \
  -t asic \
  -t ihp13 \
  -t rtl \
  -t synthesis \
  -t ihp13_backend \
  -D SYNTHESIS=1 \
  -D COMMON_CELLS_ASSERTS_OFF=1 \
  > "${script_dir}/build/backend.flist"

cd "${script_dir}"
oseda -"${OSEDA_VERSION}" yosys -c scripts/synth_backend.tcl 2>&1 \
  | tee out/hyperbus_backend_macro.log
for output in hyperbus_backend_macro.log hyperbus_backend_macro.v; do
  if [[ ! -s "${script_dir}/out/${output}" ]]; then
    echo "Backend synthesis output is missing or empty: ${output}" >&2
    exit 1
  fi
done
rm -rf "${script_dir}/build"
