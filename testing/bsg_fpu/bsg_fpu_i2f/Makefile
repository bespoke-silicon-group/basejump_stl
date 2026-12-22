# Check that every integer converts to the nearest float, ties to even, and
# to infinity when it is too large for the format, in eight formats.
.DEFAULT_GOAL := check
TOP = ../../..
BSG_TESTME_DIR = $(TOP)/bsg_fpu
BSG_TESTME_FILES = bsg_fpu_clz.sv bsg_fpu_i2f.sv
BSG_MISC_FILES = bsg_defines.sv bsg_abs.sv bsg_encode_one_hot.sv bsg_scan.sv bsg_priority_encode_one_hot_out.sv bsg_priority_encode.sv
TEST_MODULE = test
TEST_MAIN = $(TEST_MODULE).sv

SHELL := /bin/bash
.SHELLFLAGS := -o pipefail -c

include ../../Makefile.sim

ifeq ($(SIMULATOR),verilator)
BSG_IP_CORES_COMP += --top-module $(TEST_MODULE) --assert $(VERILATOR_FLAGS)
else ifeq ($(SIMULATOR),vcs)
BSG_IP_CORES_COMP += -top $(TEST_MODULE) $(VCS_FLAGS)
endif

.PHONY: check
check:
	$(BSG_IP_CORES_COMP) $(BSG_IP_CORES_SIM_INCLUDE_DIRS) $(ALL_FILES)
	$(BSG_IP_CORES_ELAB) $(TEST_MODULE)
	$(BSG_IP_CORES_SIM) | /usr/bin/tee outfile
	grep -Fq '[BSG_FINISH] bsg_fpu_i2f' outfile
