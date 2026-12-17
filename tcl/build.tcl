if {[info exists ::env(GFE_REPORT_CONGESTION)] && $::env(GFE_REPORT_CONGESTION) eq "1"} {
    set report_hook [file normalize [file join [file dirname [info script]] report_congestion.tcl]]
    set_property STEPS.PLACE_DESIGN.TCL.POST $report_hook [get_runs impl_1]
    set_property STEPS.ROUTE_DESIGN.TCL.POST $report_hook [get_runs impl_1]
}

launch_runs impl_1 -to_step write_bitstream -jobs 8
wait_on_run impl_1
