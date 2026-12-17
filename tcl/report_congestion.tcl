# Vivado runs this hook from the implementation run directory.
if {[catch {
    report_design_analysis -congestion -min_congestion_level 3 -file "congestion_${ACTIVE_STEP}.rpt"
} message]} {
    puts stderr "WARNING: Could not generate congestion report: $message"
}
