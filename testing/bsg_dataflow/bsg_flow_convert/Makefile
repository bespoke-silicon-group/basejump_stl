# check_handled: for every send_/recv_ pair that bsg_flow_convert accepts,
# connect models of the sender and the receiver and check the handshake
# for every input (test.sv).
#
# check_unhandled: for each of the four pairs that need a FIFO, check that
# the module stops the simulation with "unhandled case requires fifo"
# (test_unhandled.sv). Each pair is a separate build.
.DEFAULT_GOAL := check
TOP = ../../..
BSG_TESTME_DIR = $(TOP)/bsg_dataflow
BSG_TESTME_FILES = bsg_flow_convert.sv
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

UNHANDLED_PAIRS = 0 1 2 3

.PHONY: check check_handled check_unhandled
check: check_handled check_unhandled

check_handled:
	$(BSG_IP_CORES_COMP) $(BSG_IP_CORES_SIM_INCLUDE_DIRS) $(ALL_FILES)
	$(BSG_IP_CORES_ELAB) $(TEST_MODULE)
	$(BSG_IP_CORES_SIM) | /usr/bin/tee outfile
	grep -Fq '[BSG_FINISH] bsg_flow_convert' outfile

check_unhandled: $(foreach p,$(UNHANDLED_PAIRS),unhandled.$(p))

unhandled.%: TEST_MODULE = test_unhandled
unhandled.%:
	$(BSG_IP_CORES_COMP) $(subst @, ,$(BSG_IP_CORES_SIM_DEFINE_PARAM))UNHANDLED_PAIR=$* $(BSG_IP_CORES_SIM_INCLUDE_DIRS) $(ALL_FILES)
	$(BSG_IP_CORES_ELAB) $(TEST_MODULE)
	$(BSG_IP_CORES_SIM) | /usr/bin/tee outfile
	grep -Fq 'unhandled case requires fifo' outfile
