# Check that bsg_fifo_1r1w_large is empty after a reset of any length,
# including one that begins while it is moving words out of its 1RW memory.
.DEFAULT_GOAL := check
TOP = ../../..
BSG_TESTME_DIR = $(TOP)/bsg_dataflow
BSG_TESTME_FILES = bsg_fifo_1r1w_large.sv
BSG_MISC_FILES = bsg_defines.sv bsg_circular_ptr.sv bsg_thermometer_count.sv
BSG_DATAFLOW_FILES = bsg_fifo_1rw_large.sv bsg_serial_in_parallel_out.sv \
                     bsg_round_robin_2_to_2.sv bsg_two_fifo.sv bsg_round_robin_n_to_1.sv
BSG_MEM_FILES = bsg_mem_1r1w.sv bsg_mem_1r1w_synth.sv bsg_mem_1rw_sync.sv bsg_mem_1rw_sync_synth.sv
BSG_TEST_FILES = bsg_nonsynth_clock_gen.sv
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
	grep -Fq '[BSG_FINISH] bsg_fifo_1r1w_large_reset' outfile
