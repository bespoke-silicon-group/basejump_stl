# Run random and chained programs on a small machine built around the scheduler.
.DEFAULT_GOAL := check
TOP = ../../../..
BSG_TESTME_DIR = $(TOP)/bsg_misc
BSG_TESTME_FILES = bsg_scheduler_dataflow.sv
BSG_MISC_FILES = bsg_defines.sv \
                 bsg_scan.sv \
                 bsg_priority_encode_one_hot_out.sv \
                 bsg_encode_one_hot.sv \
                 bsg_decode.sv \
                 bsg_decode_with_v.sv \
                 bsg_circular_ptr.sv \
                 bsg_dff.sv \
                 bsg_dff_en.sv \
                 bsg_dff_reset.sv \
                 bsg_dff_chain.sv \
                 bsg_dff_reset_set_clear.sv \
                 bsg_id_pool_dealloc_alloc_one_hot.sv \
                 bsg_mux_one_hot.sv
BSG_MEM_FILES = bsg_mem_1r1w.sv \
                bsg_mem_1r1w_synth.sv \
                bsg_mem_1r1w_one_hot.sv \
                bsg_mem_multiport.sv
BSG_DATAFLOW_FILES = bsg_fifo_tracker.sv \
                     bsg_fifo_1r1w_small_unhardened.sv \
                     bsg_fifo_reorder.sv
BSG_TEST_FILES = bsg_nonsynth_clock_gen.sv
ADDITIONAL_FILES = vliw_machine.sv
TEST_MODULE = test_bsg
TEST_MAIN = $(TEST_MODULE).sv

SHELL := /bin/bash
.SHELLFLAGS := -o pipefail -c

include ../../../Makefile.sim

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
	grep -Fq '[BSG_FINISH] vliw_machine' outfile
	! grep -Eq '^Error|^Fatal|BSG_ERROR' outfile
