# Setup and hold violators of a finished FFT layout, one line per endpoint
# (debug helper; same setup as ORFS's final report).
#   util/docker_shell make DESIGN_CONFIG=/work/nmc-study/sky130hd/fft_<v>/config.mk \
#     FLOW_VARIANT=<variant> RUN_SCRIPT=/work/nmc-study/sky130hd/fft_common/violators.tcl \
#     RUN_LOG_NAME_STEM=violators run
source $::env(SCRIPTS_DIR)/load.tcl
load_design 6_final.odb 6_final.sdc
read_spef $::env(RESULTS_DIR)/6_final.spef
set_propagated_clock [all_clocks]
report_checks -path_delay max -group_path_count 400 -endpoint_path_count 1 -format end -slack_max 0
report_checks -path_delay min -group_path_count 100 -endpoint_path_count 1 -format end -slack_max 0
