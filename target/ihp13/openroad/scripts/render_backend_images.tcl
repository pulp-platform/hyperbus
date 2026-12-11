set script_dir [file dirname [file normalize [info script]]]
set flow_dir [file normalize [file join $script_dir ..]]
set out_dir [file join $flow_dir reports backend]
set image_resolution 0.05
set image_area [ord::get_die_area]

file mkdir $out_dir

set floorplan_controls {
  {"*" false}
  {"Layers/*" true}
  {"Nets/*" false}
  {"Shape Types/*" true}
  {"Instances/*" true}
  {"Misc/Instances/Names" false}
  {"Misc/Scale bar" true}
  {"Misc/Detailed view" true}
  {"Misc/Module view" false}
  {"Heat Maps/*" false}
}

set routed_controls {
  {"*" false}
  {"Layers/*" true}
  {"Nets/*" true}
  {"Shape Types/*" true}
  {"Instances/*" true}
  {"Misc/Instances/Names" false}
  {"Misc/Scale bar" true}
  {"Misc/Detailed view" true}
  {"Misc/Module view" false}
  {"Heat Maps/*" false}
}

proc render_image {area resolution controls output_path} {
  set command [list save_image -area $area -resolution $resolution]
  foreach control $controls {
    lappend command -display_option $control
  }
  lappend command $output_path
  eval $command
}

render_image $image_area $image_resolution $floorplan_controls \
  [file join $out_dir backend_floorplan.png]
render_image $image_area $image_resolution $routed_controls \
  [file join $out_dir backend_routed.png]
