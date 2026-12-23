# Check that a 1-D bsg_mesh_router (dims_p=1) routes every flit, including
# a flit addressed to the router's own node, which must leave on port P.
.DEFAULT_GOAL := check
TOP = ../../..
BSG_TESTME_DIR = $(TOP)/bsg_noc
BSG_TESTME_FILES = bsg_mesh_router.sv
BSG_MISC_FILES = bsg_defines.sv bsg_transpose.sv bsg_mux_one_hot.sv bsg_encode_one_hot.sv \
                 bsg_scan.sv bsg_arb_round_robin.sv bsg_array_concentrate_static.sv \
                 bsg_concentrate_static.sv bsg_unconcentrate_static.sv
BSG_NOC_FILES = bsg_noc_pkg.sv bsg_mesh_router_pkg.sv bsg_mesh_router_decoder_dor.sv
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
	grep -Fq '[BSG_FINISH] bsg_mesh_router_1d' outfile
