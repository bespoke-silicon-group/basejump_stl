# Check bsg_pipeline_stall_collapse, through the datapath in dut.sv, against a
# reference model for every skip_p setting, with random valid, ready and
# global stall inputs.
.DEFAULT_GOAL := check
TOP = ../../..
BSG_TESTME_DIR = $(TOP)/bsg_dataflow
BSG_TESTME_FILES = bsg_pipeline_stall_collapse.sv
BSG_MISC_FILES = bsg_defines.sv bsg_scan.sv bsg_dff_en.sv bsg_dff_reset_en.sv bsg_dff_en_segmented.sv
BSG_TEST_FILES = bsg_nonsynth_clock_gen.sv
TEST_MODULE = test_bsg
TEST_MAIN = $(TEST_MODULE).sv dut.sv

SHELL := /bin/bash
.SHELLFLAGS := -o pipefail -c

include ../../Makefile.sim

ifeq ($(SIMULATOR),verilator)
BSG_IP_CORES_COMP += --top-module $(TEST_MODULE) --assert $(VERILATOR_FLAGS)
else ifeq ($(SIMULATOR),vcs)
BSG_IP_CORES_COMP += -top $(TEST_MODULE) $(VCS_FLAGS)
endif

# Design Compiler outputs from the synth target
BSG_IP_CORES_SIM_CLEAN_FILES += WORK cksum_dir alib-52 *.mr *.pvl *.syn *.svf *.log moduleparamid

.PHONY: check synth
check:
	$(BSG_IP_CORES_COMP) $(BSG_IP_CORES_SIM_INCLUDE_DIRS) $(ALL_FILES)
	$(BSG_IP_CORES_ELAB) $(TEST_MODULE)
	$(BSG_IP_CORES_SIM) | /usr/bin/tee outfile
	grep -Fq '[BSG_FINISH] bsg_pipeline_stall_collapse' outfile

synth:
	$(DC_SHELL) -f synth.tcl
