# Connect two bsg_channel_tunnel_wormhole instances back to back and check, for
# several configurations, that a consumer stalled in the middle of a packet
# never blocks the multiplexed link or the other channels.
.DEFAULT_GOAL := check
TOP = ../../..
BSG_TESTME_DIR = $(TOP)/bsg_dataflow
BSG_TESTME_FILES = bsg_channel_tunnel_wormhole.sv
BSG_MISC_FILES = bsg_defines.sv
BSG_TEST_FILES = bsg_nonsynth_clock_gen.sv
TEST_MODULE = test_bsg
TEST_MAIN = $(TEST_MODULE).sv

SHELL := /bin/bash
.SHELLFLAGS := -o pipefail -c

include ../../Makefile.sim

# The remaining modules are found in the library directories.
BSG_IP_CORES_COMP += -y $(TOP)/bsg_misc -y $(TOP)/bsg_dataflow \
                     -y $(TOP)/bsg_mem +libext+.sv+.v
BSG_IP_CORES_SIM_INCLUDE_DIRS += +incdir+$(TOP)/bsg_noc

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
	grep -Fq '[BSG_FINISH] bsg_channel_tunnel_wormhole' outfile
