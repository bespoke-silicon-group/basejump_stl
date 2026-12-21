# Check every float-to-int conversion, signed and unsigned, in eight formats,
# including formats with a narrow exponent (e_p=3).
.DEFAULT_GOAL := check
TOP = ../../..
BSG_TESTME_DIR = $(TOP)/bsg_fpu
BSG_TESTME_FILES = bsg_fpu_preprocess.sv bsg_fpu_f2i.sv
BSG_MISC_FILES = bsg_defines.sv
TEST_MODULE = test
TEST_MAIN = $(TEST_MODULE).sv

SHELL := /bin/bash
.SHELLFLAGS := -o pipefail -c

include ../../Makefile.sim

# bsg_fpu_f2i.sv includes bsg_fpu_defines.svh
ifeq ($(SIMULATOR),verilator)
BSG_IP_CORES_COMP += --top-module $(TEST_MODULE) --assert $(VERILATOR_FLAGS)
BSG_IP_CORES_SIM_INCLUDE_DIRS += +incdir+$(TOP)/bsg_fpu
else ifeq ($(SIMULATOR),vcs)
BSG_IP_CORES_COMP += -top $(TEST_MODULE) $(VCS_FLAGS)
BSG_IP_CORES_SIM_INCLUDE_DIRS += +incdir+$(TOP)/bsg_fpu
else
BSG_IP_CORES_SIM_INCLUDE_DIRS += -i $(TOP)/bsg_fpu
endif

.PHONY: check
check:
	$(BSG_IP_CORES_COMP) $(BSG_IP_CORES_SIM_INCLUDE_DIRS) $(ALL_FILES)
	$(BSG_IP_CORES_ELAB) $(TEST_MODULE)
	$(BSG_IP_CORES_SIM) | /usr/bin/tee outfile
	grep -Fq '[BSG_FINISH] bsg_fpu_f2i' outfile
