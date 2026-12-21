# Check bsg_fpu_add_sub against an exact reference in seven formats, including
# formats with a narrow exponent (e_p=3) and a wide mantissa (e_p=4, m_p=13).
.DEFAULT_GOAL := check
TOP = ../../..
BSG_TESTME_DIR = $(TOP)/bsg_fpu
BSG_TESTME_FILES = bsg_fpu_preprocess.sv bsg_fpu_sticky.sv bsg_fpu_clz.sv bsg_fpu_add_sub.sv
BSG_MISC_FILES = bsg_defines.sv bsg_less_than.sv bsg_scan.sv bsg_encode_one_hot.sv \
                 bsg_priority_encode_one_hot_out.sv bsg_priority_encode.sv bsg_reduce.sv
TEST_MODULE = test
TEST_MAIN = $(TEST_MODULE).sv

SHELL := /bin/bash
.SHELLFLAGS := -o pipefail -c

include ../../Makefile.sim

# bsg_fpu_add_sub.sv includes bsg_fpu_defines.svh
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
	grep -Fq '[BSG_FINISH] bsg_fpu_add_sub' outfile
