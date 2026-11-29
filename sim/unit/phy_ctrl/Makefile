IVERILOG ?= iverilog
VVP ?= vvp
GTKWAVE ?= gtkwave
ROOT := $(abspath ../../..)
BUILD_DIR ?= $(ROOT)/build/phy_ctrl
SIM_PROFILE ?= 1
RTL = $(wildcard $(ROOT)/rtl/phy/phy_ctrl/*.v)
TB_TOP = phy_ctrl_TB
TB = $(TB_TOP).v $(ROOT)/sim/models/phy_ctrl_neighbors_model.v
FST = $(BUILD_DIR)/$(TB_TOP).fst

.DELETE_ON_ERROR:
.PHONY: test sim wave compile
test: compile
	cd "$(BUILD_DIR)" && $(VVP) $(TB_TOP)_p0.out
	cd "$(BUILD_DIR)" && $(VVP) $(TB_TOP)_p1.out

sim: $(BUILD_DIR)/$(TB_TOP)_p$(SIM_PROFILE).out
	cd "$(BUILD_DIR)" && $(VVP) $(TB_TOP)_p$(SIM_PROFILE).out -fst +waves
	$(MAKE) wave

wave:
	@test -s "$(FST)" || { echo "Faltan ondas en $(FST). Ejecuta make sim."; exit 1; }
	$(GTKWAVE) "$(FST)"

compile: $(BUILD_DIR)/$(TB_TOP)_p0.out $(BUILD_DIR)/$(TB_TOP)_p1.out

$(BUILD_DIR)/$(TB_TOP)_p%.out: $(TB) $(RTL) Makefile
	mkdir -p "$(BUILD_DIR)"
	$(IVERILOG) -g2012 -Wall -Wno-timescale -s $(TB_TOP) -P$(TB_TOP).PROFILE=$* -o "$@" $(TB) $(RTL)
