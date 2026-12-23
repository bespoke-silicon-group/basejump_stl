# Two-channel bsg_link_ddr_upstream -> bsg_link_ddr_downstream with the
# channels' tokens arriving at different times.
.DEFAULT_GOAL := check
TOP = ../../..
BSG_TESTME_DIR = $(TOP)/bsg_link
BSG_TESTME_FILES = bsg_link_oddr_phy.sv bsg_link_iddr_phy.sv \
                   bsg_link_source_sync_upstream.sv bsg_link_source_sync_downstream.sv \
                   bsg_link_ddr_upstream.sv bsg_link_ddr_downstream.sv
BSG_MISC_FILES = bsg_defines.sv bsg_and.sv bsg_array_reverse.sv bsg_circular_ptr.sv \
                 bsg_clkgate_optional.sv bsg_counter_clear_up.sv bsg_dff.sv bsg_dff_en.sv \
                 bsg_dff_en_bypass.sv bsg_dff_reset.sv bsg_dff_reset_set_clear.sv bsg_dlatch.sv \
                 bsg_gray_to_binary.sv bsg_mux.sv bsg_scan.sv
BSG_ASYNC_FILES = bsg_sync_sync.sv bsg_launch_sync_sync.sv bsg_async_ptr_gray.sv \
                  bsg_async_fifo.sv bsg_async_credit_counter.sv
BSG_MEM_FILES = bsg_mem_1r1w.sv bsg_mem_1r1w_synth.sv bsg_mem_1r1w_sync.sv bsg_mem_1r1w_sync_synth.sv
BSG_DATAFLOW_FILES = bsg_two_fifo.sv bsg_one_fifo.sv bsg_fifo_tracker.sv bsg_fifo_1r1w_small.sv \
                     bsg_fifo_1r1w_small_unhardened.sv bsg_fifo_1r1w_small_hardened.sv \
                     bsg_round_robin_1_to_n.sv bsg_parallel_in_serial_out.sv \
                     bsg_serial_in_parallel_out_full.sv
TEST_MODULE = test
TEST_MAIN = $(TEST_MODULE).sv

SHELL := /bin/bash
.SHELLFLAGS := -o pipefail -c

include ../../Makefile.sim

ifeq ($(SIMULATOR),verilator)
BSG_IP_CORES_COMP += --top-module $(TEST_MODULE) $(VERILATOR_FLAGS)
else ifeq ($(SIMULATOR),vcs)
BSG_IP_CORES_COMP += -top $(TEST_MODULE) $(VCS_FLAGS)
endif

.PHONY: check
check:
	$(BSG_IP_CORES_COMP) $(BSG_IP_CORES_SIM_INCLUDE_DIRS) $(ALL_FILES)
	$(BSG_IP_CORES_ELAB) $(TEST_MODULE)
	$(BSG_IP_CORES_SIM) | /usr/bin/tee outfile
	grep -Fq '[BSG_FINISH] bsg_link_ddr multichannel test' outfile
