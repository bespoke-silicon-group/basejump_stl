# Check that bsg_async_credit_counter gives exactly max_tokens_p << decimation
# credits after reset, and the right number after tokens are returned,
# including token counters wider than 32 bits.
.DEFAULT_GOAL := check
TOP = ../../..
BSG_TESTME_DIR = $(TOP)/bsg_async
BSG_TESTME_FILES = bsg_async_credit_counter.sv
BSG_MISC_FILES = bsg_defines.sv bsg_scan.sv bsg_gray_to_binary.sv
BSG_ASYNC_FILES = bsg_launch_sync_sync.sv bsg_async_ptr_gray.sv
TEST_MODULE = test_bsg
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
	grep -Fq '[BSG_FINISH] bsg_async_credit_counter_reset' outfile
