# usage (from this directory): vivado -mode batch -source build.tcl
set part xc7s25csga324-1
read_verilog helio_soc.v arty_s7_top.v ../../cpu.v ../../clu.v ../../lsu.v ../../alu.v
read_xdc arty_s7.xdc
synth_design -top arty_s7_top -part $part
write_checkpoint -force post_synth.dcp
opt_design
place_design
phys_opt_design
route_design
write_checkpoint -force post_route.dcp
report_utilization -file utilization.rpt
report_timing_summary -file timing.rpt -max_paths 5
report_drc -file drc.rpt
write_bitstream -force helio_arty_s7.bit
