IVERILOG ?= iverilog
VVP ?= vvp
GTKWAVE ?= gtkwave
ROOT := $(abspath ../../..)
BUILD_DIR ?= $(ROOT)/build/mipi_tx
SIM_PROFILE ?= 1

INIT_SIM = $(ROOT)/sim/unit/init_sequencer
INIT_RTL = $(ROOT)/rtl/init_sequencer
MIPI = $(ROOT)/rtl/mipi_tx
INIT_HEX = $(INIT_RTL)/init_mem.hex
ROM_DIR = $(ROOT)/build/init_sequencer
ROM = $(ROM_DIR)/init_mem_table.vh
RTL = $(wildcard $(MIPI)/*.v $(MIPI)/link_fsm/*.v $(MIPI)/lp_tx/*.v $(MIPI)/hs_packer/*.v \
	$(MIPI)/phy_if/*.v $(INIT_RTL)/*.v $(ROOT)/rtl/video_source/*.v)
TB_TOP = mipi_tx_TB
TB = $(TB_TOP).v $(ROOT)/sim/models/mipi_tx_phy_model.v
FST = $(BUILD_DIR)/$(TB_TOP).fst

.DELETE_ON_ERROR:
.PHONY: test test-reg sim wave compile
test: compile
	cd "$(BUILD_DIR)" && $(VVP) $(TB_TOP)_p0.out "+init_hex=$(INIT_HEX)"
	cd "$(BUILD_DIR)" && $(VVP) $(TB_TOP)_p1.out "+init_hex=$(INIT_HEX)"

test-reg: $(BUILD_DIR)/reg_TB.out
	cd "$(BUILD_DIR)" && $(VVP) reg_TB.out

$(BUILD_DIR)/reg_TB.out: $(ROOT)/sim/unit/reg_0/reg_TB.v $(MIPI)/reg_0.v Makefile
	mkdir -p "$(BUILD_DIR)"
	$(IVERILOG) -g2012 -Wall -Wno-timescale -s reg_TB -o "$@" $(filter %.v,$^)

sim: $(BUILD_DIR)/$(TB_TOP)_p$(SIM_PROFILE).out
	cd "$(BUILD_DIR)" && $(VVP) $(TB_TOP)_p$(SIM_PROFILE).out -fst "+init_hex=$(INIT_HEX)" +waves
	$(MAKE) wave

wave:
	@test -s "$(FST)" || { echo "Faltan ondas en $(FST). Ejecuta make sim."; exit 1; }
	$(GTKWAVE) "$(FST)"

compile: $(BUILD_DIR)/$(TB_TOP)_p0.out $(BUILD_DIR)/$(TB_TOP)_p1.out

$(ROM): $(INIT_HEX) $(ROOT)/tools/rom/gen_init_mem_table.py $(INIT_SIM)/Makefile
	$(MAKE) -C "$(INIT_SIM)" rom BUILD_DIR="$(abspath $(ROM_DIR))"

$(BUILD_DIR)/$(TB_TOP)_p%.out: $(TB) $(RTL) $(ROM) Makefile
	mkdir -p "$(BUILD_DIR)"
	$(IVERILOG) -g2012 -Wall -Wno-timescale -I"$(ROM_DIR)" -s $(TB_TOP) \
		-P$(TB_TOP).PROFILE=$* -o "$@" $(TB) $(RTL)
