# Check that one-entry memories (els_p = 1) ignore the value of their
# one-bit address, as their address assertions allow.
.DEFAULT_GOAL := check
TOP = ../../..
BSG_TESTME_DIR = $(TOP)/bsg_mem
BSG_TESTME_FILES = bsg_mem_1r1w_synth.sv bsg_mem_1r1w.sv bsg_mem_1r1w_sync_synth.sv bsg_mem_1r1w_sync.sv bsg_mem_1rw_sync_synth.sv bsg_mem_1rw_sync.sv bsg_mem_1rw_sync_mask_write_bit_synth.sv bsg_mem_1rw_sync_mask_write_bit.sv bsg_mem_1rw_sync_mask_write_byte_synth.sv bsg_mem_1rw_sync_mask_write_byte.sv bsg_mem_1rw_sync_mask_write_var.sv
BSG_MISC_FILES = bsg_defines.sv bsg_dlatch.sv bsg_clkgate_optional.sv bsg_dff.sv bsg_dff_en_bypass.sv bsg_dff_en.sv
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
	grep -Fq '[BSG_FINISH] bsg_mem els_p=1' outfile
