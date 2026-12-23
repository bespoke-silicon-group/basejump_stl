# Check that bsg_cam_1r1w and bsg_cam_1r1w_sync keep every entry until a
# later write replaces it or a nuke clears it, including across idle cycles.
.DEFAULT_GOAL := check
TOP = ../../..
BSG_TESTME_DIR = $(TOP)/bsg_mem
BSG_TESTME_FILES = bsg_mem_1r1w_one_hot.sv bsg_cam_1r1w_tag_array.sv bsg_cam_1r1w_replacement.sv bsg_cam_1r1w.sv bsg_cam_1r1w_sync.sv
BSG_MISC_FILES = bsg_defines.sv bsg_dff.sv bsg_dff_en.sv bsg_dff_reset_en.sv bsg_decode.sv bsg_encode_one_hot.sv bsg_scan.sv bsg_priority_encode_one_hot_out.sv bsg_priority_encode.sv bsg_mux.sv bsg_mux_one_hot.sv bsg_mux_segmented.sv bsg_mux_bitwise.sv bsg_lru_pseudo_tree_decode.sv bsg_lru_pseudo_tree_encode.sv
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
	grep -Fq '[BSG_FINISH] bsg_cam_1r1w' outfile
