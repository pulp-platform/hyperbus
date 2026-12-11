#!/usr/bin/env bash
# Copyright 2026 ETH Zurich and University of Bologna.
# Solderpad Hardware License, Version 0.51, see LICENSE for details.
# SPDX-License-Identifier: SHL-0.51

set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export EZ130_ROOT="${EZ130_ROOT:-/foss/pdks/ihp-sg13g2/libs.ref/ez130_8t}"

mkdir -p "${script_dir}/build/backend/streamout"
rm -rf "${script_dir}/reports/backend"
mkdir -p "${script_dir}/reports/backend"
mkdir -p "${script_dir}/out/backend"

cd "${script_dir}"
oseda -2026.11 openroad -no_init -exit scripts/backend.tcl 2>&1 \
  | tee reports/backend/openroad.log

last_route_drc="$(rg 'Number of violations =' reports/backend/openroad.log | tail -1)"
if [[ ! -f reports/backend/route_drc.rpt ]] ||
    [[ ! "${last_route_drc}" =~ =[[:space:]]+0\.?$ ]] ||
    [[ -s reports/backend/route_drc.rpt ]]; then
  echo "Backend routing has DRC violations" >&2
  exit 1
fi

validate_backend_reports() {
local report_dir="$1"
local report
for report in timing_setup.rpt timing_hold.rpt; do
  if [[ ! -s "${report_dir}/${report}" ]]; then
    echo "Backend timing report is missing or empty: ${report_dir}/${report}" >&2
    exit 1
  fi
done
if rg -q '\(VIOLATED\)' \
    "${report_dir}/timing_setup.rpt" \
    "${report_dir}/timing_hold.rpt"; then
  echo "Backend timing has violations: ${report_dir}" >&2
  exit 1
fi

local focused_reports=(
  timing_tx_data_setup.rpt
  timing_tx_data_hold.rpt
  timing_tx_control.rpt
  timing_tx_oe.rpt
  timing_tx_oe_assert.rpt
  timing_tx_oe_release.rpt
  timing_tx_cs.rpt
  timing_tx_q0.rpt
  timing_tx_q1.rpt
  timing_tx_select_rise_setup.rpt
  timing_tx_select_fall_setup.rpt
  timing_tx_select_rise_hold.rpt
  timing_tx_select_fall_hold.rpt
  timing_rx_capture_0_setup.rpt
  timing_rx_capture_0_hold.rpt
  timing_rx_capture_1_setup.rpt
  timing_rx_capture_1_hold.rpt
  timing_rx_sample_0_setup.rpt
  timing_rx_sample_0_hold.rpt
  timing_rx_sample_1_setup.rpt
  timing_rx_sample_1_hold.rpt
  timing_rx_internal_0.rpt
  timing_rx_internal_1.rpt
  timing_cdc_sync.rpt
  timing_cdc_stage1.rpt
  timing_cdc_payload.rpt
  timing_reset.rpt
  timing_reset_oe.rpt
  timing_host_input_hold.rpt
  timing_reset_rwds.rpt
  timing_soft_reset_rwds.rpt
  timing_rwds_latency.rpt
  timing_rwds_latency_hold.rpt
  timing_clock_gate_hyper.rpt
  timing_clock_gate_rwds.rpt
)
for report in "${focused_reports[@]}"; do
  report="${report_dir}/${report}"
  if [[ ! -s "${report}" ]] || rg -qi 'No paths found' "${report}"; then
    echo "Focused timing report is empty: ${report}" >&2
    exit 1
  fi
done

for phy in {0..1}; do
  if ! rg -q "clk_hyper_tx_${phy}" "${report_dir}/clocks.rpt"; then
    echo "Clock report is missing PHY${phy} TX clock: ${report_dir}" >&2
    exit 1
  fi
done

for chip in {0..7}; do
  if ! rg -q "Endpoint: hyper_cs_no\\[${chip}\\]" \
      "${report_dir}/timing_tx_cs.rpt"; then
    echo "Chip-select timing report is missing CS${chip}" >&2
    exit 1
  fi
done

for phy in {0..1}; do
  for phase in capture sample; do
    for analysis in setup hold; do
      report="${report_dir}/timing_rx_${phase}_${phy}_${analysis}.rpt"
      for bit in $(seq $((phy * 8)) $((phy * 8 + 7))); do
        if ! rg -q "Startpoint: hyper_dq_i\\[${bit}\\]" "${report}"; then
          echo "RX timing report is missing DQ${bit}: ${report}" >&2
          exit 1
        fi
      done
    done
  done
done

for phy in {0..1}; do
  if ! rg -q "gen_phy\\[${phy}\\].*i_rx_rwds_cdc_fifo" \
      "${report_dir}/timing_cdc_payload.rpt"; then
    echo "CDC payload timing report is missing PHY${phy}" >&2
    exit 1
  fi
done

payload_endpoint_count="$(
  rg -o '^Endpoint: .*' "${report_dir}/timing_cdc_payload.rpt" |
    sort -u | wc -l
)"
if [[ "${payload_endpoint_count}" -ne 32 ]]; then
  echo "CDC payload report has ${payload_endpoint_count}/32 endpoints" >&2
  exit 1
fi

if [[ ! -f "${report_dir}/design_rules.rpt" ]]; then
  echo "Backend design-rule report is missing: ${report_dir}" >&2
  exit 1
fi
if [[ -s "${report_dir}/design_rules.rpt" ]]; then
  echo "Backend design-rule timing checks have violations: ${report_dir}" >&2
  exit 1
fi

for report in \
  check_unconstrained_endpoints.rpt check_no_output_delay.rpt \
  check_no_input_delay.rpt check_no_clock.rpt check_multiple_clock.rpt \
  check_loops.rpt check_generated_clocks.rpt; do
  if [[ ! -f "${report_dir}/${report}" ]]; then
    echo "Backend timing check report is missing: ${report_dir}/${report}" >&2
    exit 1
  fi
done

check_endpoint_whitelist() {
  local report="$1"
  local allowed_regex="$2"
  local endpoint

  while IFS= read -r endpoint; do
    if [[ -n "${allowed_regex}" && "${endpoint}" =~ ${allowed_regex} ]]; then
      continue
    fi
    echo "Unexpected timing endpoint in ${report}: ${endpoint}" >&2
    exit 1
  done < <(sed -n '/^Warning: There are /,$s/^  //p' "${report}")
}

# Pad CK ports are timing references rather than data endpoints.
check_endpoint_whitelist "${report_dir}/check_unconstrained_endpoints.rpt" \
  '^hyper_ck_(o|no)\[[0-9]+\]$'
check_endpoint_whitelist "${report_dir}/check_no_output_delay.rpt" \
  '^hyper_ck_(o|no)\[[0-9]+\]$'
check_endpoint_whitelist "${report_dir}/check_no_input_delay.rpt" ''
check_endpoint_whitelist "${report_dir}/check_no_clock.rpt" ''
check_endpoint_whitelist "${report_dir}/check_multiple_clock.rpt" ''

if [[ -s "${report_dir}/check_loops.rpt" ]] ||
    [[ -s "${report_dir}/check_generated_clocks.rpt" ]]; then
  echo "Backend clock/loop sanity checks failed: ${report_dir}" >&2
  exit 1
fi
}

for duty in .45 .55; do
  duty_label="${duty#.}"
  report_dir="reports/backend/rwds_${duty_label}"
  mkdir -p "${report_dir}"
  BACKEND_REPORT_DIR="${script_dir}/${report_dir}" RWDS_DUTY="${duty}" \
    oseda -2026.11 openroad -no_init -exit \
      scripts/check_backend.tcl 2>&1 | tee "${report_dir}/openroad.log"
  validate_backend_reports "${report_dir}"
done

timing_model="out/backend/hyperbus_backend_macro.lib"
if rg -q 'related_pin[[:space:]]*:[[:space:]]*"hyper_ck_(o|no)\[' \
    "${timing_model}"; then
  echo "Backend timing model has self-related HyperBus CK arcs" >&2
  exit 1
fi

rx_timing_arc_count="$(
  rg -c 'related_pin[[:space:]]*:[[:space:]]*"hyper_rwds_i\[' \
    "${timing_model}" || true
)"
if [[ "${rx_timing_arc_count}" -ne 64 ]]; then
  echo "Backend timing model has ${rx_timing_arc_count}/64 RX DQ timing arcs" >&2
  exit 1
fi

clock_pin_count="$(
  rg -c 'clock[[:space:]]*:[[:space:]]*true' "${timing_model}" || true
)"
if [[ "${clock_pin_count}" -ne 3 ]]; then
  echo "Backend timing model has ${clock_pin_count}/3 clock input pins" >&2
  exit 1
fi

check_ck_propagation_arc() {
  local pin="$1"
  local sense="$2"
  if ! awk -v pin="${pin}" -v sense="${sense}" '
    function has_sense(text, wanted, count, lines, idx, value) {
      count = split(text, lines, "\n")
      for (idx = 1; idx <= count; idx++) {
        if (lines[idx] ~ /timing_sense[[:space:]]*:/) {
          value = lines[idx]
          sub(/^.*timing_sense[[:space:]]*:[[:space:]]*/, "", value)
          gsub(/[;[:space:]\"]/, "", value)
          if (value == wanted) return 1
        }
      }
      return 0
    }
    {
      line = $0
      if (!in_pin && index(line, "pin (\"" pin "\")")) {
        in_pin = 1
        pin_depth = 0
        pin_opened = 0
      }
      if (!in_pin) next
      if (!in_arc && line ~ /timing[[:space:]]*\(/) {
        in_arc = 1
        arc_depth = 0
        arc_opened = 0
        arc = ""
      }
      if (in_arc) {
        arc = arc line "\n"
        braces = line
        opens = gsub(/\{/, "", braces)
        closes = gsub(/\}/, "", braces)
        arc_depth += opens - closes
        if (opens > 0) arc_opened = 1
        if (arc_opened && arc_depth == 0) {
          if (arc ~ /related_pin[[:space:]]*:[[:space:]]*\"clk_i\"/ &&
              has_sense(arc, sense) &&
              arc ~ /cell_rise[[:space:]]*\(/ &&
              arc ~ /cell_fall[[:space:]]*\(/) found = 1
          in_arc = 0
        }
      }
      braces = line
      opens = gsub(/\{/, "", braces)
      closes = gsub(/\}/, "", braces)
      pin_depth += opens - closes
      if (opens > 0) pin_opened = 1
      if (pin_opened && pin_depth == 0) {
        if (found) exit 0
        exit 1
      }
    }
    END { if (!found) exit 1 }
  ' "${timing_model}"; then
    echo "Backend timing model is missing clk_i-to-${pin} ${sense} rise/fall arcs" >&2
    exit 1
  fi
}

for phy in 0 1; do
  check_ck_propagation_arc "hyper_ck_o[${phy}]" positive_unate
  check_ck_propagation_arc "hyper_ck_no[${phy}]" negative_unate
done

cp -f out/backend/hyperbus_backend_macro.def \
  build/backend/streamout/hyperbus_backend_macro.def

oseda -2026.11 klayout -zz \
  -rd "design_name=hyperbus_backend_macro" \
  -rd "in_def=${script_dir}/build/backend/streamout/hyperbus_backend_macro.def" \
  -rd "extra_lefs=${script_dir}/out/delay_line/hyperbus_delay.lef" \
  -rd "in_files=${EZ130_ROOT}/gds/ez130_8t.gds ${script_dir}/out/delay_line/hyperbus_delay.gds" \
  -rd "out_file=${script_dir}/out/backend/hyperbus_backend_macro.gds" \
  -rd "tech_file=${script_dir}/scripts/sg13cmos5l.lyt" \
  -rd "layer_map=${script_dir}/scripts/sg13cmos5l.map" \
  -rd "seal_file=" \
  -rd "config_file=" \
  -rd "allow_empty=" \
  -rm scripts/def2stream.py

for output in \
  hyperbus_backend_macro.def \
  hyperbus_backend_macro.gds \
  hyperbus_backend_macro.lef \
  hyperbus_backend_macro.lib \
  hyperbus_backend_macro.odb \
  hyperbus_backend_macro.sdc \
  hyperbus_backend_macro.sdf \
  hyperbus_backend_macro.stub.v \
  hyperbus_backend_macro.v \
  hyperbus_backend_macro_lvs.v; do
  if [[ ! -s "${script_dir}/out/backend/${output}" ]]; then
    echo "Backend delivery is missing or empty: ${output}" >&2
    exit 1
  fi
done

rm -rf "${script_dir}/build/backend"
rmdir "${script_dir}/build" 2>/dev/null || true
