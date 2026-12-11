# Copyright 2026 ETH Zurich and University of Bologna.
# Solderpad Hardware License, Version 0.51, see LICENSE for details.
# SPDX-License-Identifier: SHL-0.51

source [file join [file dirname [info script]] .. src timing_codes.tcl]

proc write_delay_line_timing {out_dir cell parasitics} {
  global hyperbus_tx_delay_code hyperbus_rx_delay_code
  set delay_cases [list $hyperbus_tx_delay_code $hyperbus_rx_delay_code]
  set slews {0.01 0.025 0.05 0.075 0.1 0.2 0.5}
  set loads {0.001 0.004 0.01 0.015 0.02 0.04 0.08 0.132 0.2}
  if {abs([sta::time_sta_ui 1e-9] - 1.0) > 1e-6 ||
      abs([sta::capacitance_sta_ui 1e-12] - 1.0) > 1e-6} {
    error "Delay-line characterization requires ns and pF units"
  }
  set input [get_ports in_i]
  set output [get_ports out_o]
  set output_pin [sta::get_port_pin $output]
  set tables [dict create]
  set caps [dict create]
  try {
    foreach delay_case $delay_cases {
      set_delay_case $delay_case
      set case_tables [dict create]
      foreach slew $slews {
        set_input_transition $slew $input
        set rows [dict create]
        foreach load $loads {
          set_load $load $output
          # Estimated RC includes the output load and must be rebuilt for each sample.
          estimate_parasitics -$parasitics
          foreach mode {min max} {
            foreach edge {rise fall} {
              if {[llength [find_timing_paths -from $input -to $output \
                      -path_delay ${mode}_${edge}]] != 1} {
                error "Missing $mode $edge delay-line timing path"
              }
              foreach quantity {arrival slew} {
                set value [get_property $output_pin ${quantity}_${mode}_${edge}]
                if {!($value > 0.0 && $value < Inf)} {
                  error "Invalid delay-line $quantity: $value"
                }
                dict lappend rows ${mode}_${edge}_${quantity} $value
              }
            }
          }
        }
        dict for {key row} $rows {
          dict lappend case_tables $key [join $row {, }]
        }
      }
      dict set tables $delay_case $case_tables
      foreach port [all_inputs] {
        set name [get_full_name $port]
        set net [[sta::get_port_pin $port] net]
        foreach mode {min max} {
          set cap 0.0
          if {$net ne "NULL"} {
            set cap [sta::capacitance_sta_ui [$net capacitance [sta::cmd_scene] $mode]]
          }
          if {!($cap >= 0.0 && $cap < Inf)} {
            error "Invalid delay-line input capacitance for $name: $cap"
          }
          if {![dict exists $caps $name]} {
            dict set caps $name [dict create min $cap max $cap]
          }
          dict set caps $name min [expr {min([dict get $caps $name min], $cap)}]
          dict set caps $name max [expr {max([dict get $caps $name max], $cap)}]
        }
      }
    }
  } finally {
    set_input_transition 0.05 $input
    set_load 0.01 $output
    estimate_parasitics -$parasitics
  }

  set die [[ord::get_db_block] getDieArea]
  set area [expr {[ord::dbu_to_microns [$die dx]] * [ord::dbu_to_microns [$die dy]]}]
  foreach mode {min max} suffix {early late} {
    set fp [open [file join $out_dir ${cell}_${suffix}.lib] w]
    puts $fp "library (${cell}_${suffix}) \{"
    puts $fp "  comment : \"TT, static TX delay_i=[format 0x%02X $hyperbus_tx_delay_code], RX delay_i=[format 0x%02X $hyperbus_rx_delay_code], estimated RC; nominal $suffix view\";"
    puts $fp {  delay_model : table_lookup;
  time_unit : "1ns";
  capacitive_load_unit (1, pF);
  voltage_unit : "1V";
  nom_process : 1.0;
  nom_voltage : 1.2;
  nom_temperature : 25.0;
  input_threshold_pct_rise : 50;
  input_threshold_pct_fall : 50;
  output_threshold_pct_rise : 50;
  output_threshold_pct_fall : 50;
  slew_lower_threshold_pct_rise : 20;
  slew_lower_threshold_pct_fall : 20;
  slew_upper_threshold_pct_rise : 80;
  slew_upper_threshold_pct_fall : 80;
  slew_derate_from_library : 1.0;
  lu_table_template (delay_table) {
    variable_1 : input_net_transition;
    variable_2 : total_output_net_capacitance;
  }
  type (delay_bus) {
    base_type : array;
    data_type : bit;
    bit_width : 8;
    bit_from : 7;
    bit_to : 0;
    downto : true;
  }}
    puts $fp "  cell ($cell) \{"
    puts $fp "    area : $area;"
    puts $fp {    is_macro_cell : true;}
    puts $fp {    pg_pin (VDD) { voltage_name : VDD; pg_type : primary_power; }
    pg_pin (VSS) { voltage_name : VSS; pg_type : primary_ground; }}
    write_delay_line_input_pin $fp in_i [dict get $caps in_i] [lindex $slews end]
    puts $fp "    bus (delay_i) \{\n      bus_type : delay_bus;\n      direction : input;"
    for {set bit 7} {$bit >= 0} {incr bit -1} {
      set name [format {delay_i[%d]} $bit]
      write_delay_line_input_pin $fp $name [dict get $caps $name] [lindex $slews end]
    }
    puts $fp "    \}"
    puts $fp "    pin (out_o) \{"
    puts $fp "      max_capacitance : [lindex $loads end];"
    puts $fp {      direction : output;
      function : "in_i";
      related_power_pin : VDD;
      related_ground_pin : VSS;}
    foreach delay_case $delay_cases {
      set condition {}
      set sdf_condition {}
      for {set bit 7} {$bit >= 0} {incr bit -1} {
        set value [expr {($delay_case >> $bit) & 1}]
        set invert [expr {$value ? "" : "!"}]
        lappend condition [format {%sdelay_i[%d]} $invert $bit]
        lappend sdf_condition [format {delay_i[%d] == 1'b%d} $bit $value]
      }
      puts $fp "      timing () \{"
      puts $fp "        when : \"[join $condition { & }]\";"
      puts $fp "        sdf_cond : \"[join $sdf_condition { && }]\";"
      puts $fp {        related_pin : "in_i";
        timing_sense : positive_unate;
        timing_type : combinational;}
      foreach edge {rise fall} {
        foreach quantity {arrival slew} name [list cell_$edge ${edge}_transition] {
          puts $fp "        $name (delay_table) \{"
          puts $fp "          index_1 (\"[join $slews {, }]\");"
          puts $fp "          index_2 (\"[join $loads {, }]\");"
          puts $fp "          values (\"[join [delay_line_nominal_rows $tables $delay_case ${edge}_${quantity}] {", \
                  "}]\");"
          puts $fp "        \}"
        }
      }
      puts $fp "      \}"
    }
    puts $fp "    \}\n  \}\n\}"
    close $fp
  }
  file copy -force [file join $out_dir ${cell}_late.lib] [file join $out_dir $cell.lib]
}

# Min and max differ by STA taking conditional arcs that cannot co-occur, not by
# silicon variation; the calibrated code absorbs the rest. Both views are the
# midpoint, and backend.sdc carries the residual uncertainty.
proc delay_line_nominal_rows {tables delay_case key} {
  set rows {}
  foreach lo [dict get $tables $delay_case min_$key] \
          hi [dict get $tables $delay_case max_$key] {
    set row {}
    foreach a [split $lo ,] b [split $hi ,] {
      lappend row [format %.6f [expr {0.5 * ($a + $b)}]]
    }
    lappend rows [join $row {, }]
  }
  return $rows
}

proc write_delay_line_input_pin {fp name caps max_slew} {
  set cap_min [dict get $caps min]
  set cap_max [dict get $caps max]
  puts $fp "    pin (\"$name\") \{"
  puts $fp {      direction : input;
      related_power_pin : VDD;
      related_ground_pin : VSS;}
  puts $fp "      capacitance : $cap_max;"
  if {$name eq "in_i"} {
    puts $fp "      max_transition : $max_slew;"
  }
  # Net capacitance bounds cover both operating points and input edges.
  foreach edge {rise fall} {
    puts $fp "      ${edge}_capacitance : $cap_max;"
    puts $fp "      ${edge}_capacitance_range ($cap_min, $cap_max);"
  }
  puts $fp "    \}"
}
