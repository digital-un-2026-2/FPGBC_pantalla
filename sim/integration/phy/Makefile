IVERILOG ?= iverilog
VVP ?= vvp
GTKWAVE ?= gtkwave
YOSYS ?= yosys
NEXTPNR ?= yowasp-nextpnr-himbaechel-gowin
PYTHON ?= python3
ROOT := $(abspath ../../..)
BUILD_DIR ?= $(ROOT)/build/$(if $(filter 1,$(SUPERVISED)),phy_supervisor,phy)
INIT_HZ ?= 55000000
SIM_DELAY ?= 0

PHY = $(ROOT)/rtl/phy
MIPI = $(ROOT)/rtl/mipi_tx
INIT = $(ROOT)/rtl/init_sequencer
INIT_SIM = $(ROOT)/sim/unit/init_sequencer
INIT_HEX = $(INIT)/init_mem.hex
ROM = $(ROOT)/build/init_sequencer/init_mem_table.vh
REG_0 = $(MIPI)/reg_0.v
MODELS = $(ROOT)/sim/models
CHECKS = $(ROOT)/sim/checks
PROBES = $(ROOT)/tools/probes
PROBE = $(PROBES)/phy/route_probe.v
CST = $(PROBES)/dphy_pads/route_probe.cst
# Conservar la posición de reg_0 en la síntesis de la sonda.
RTL = $(PHY)/phy.v $(PHY)/clock_ddr.v $(PHY)/clock_gen.v $(PHY)/dphy_pads.v $(PHY)/hs_serializer.v \
	$(filter-out $(REG_0),$(wildcard $(PHY)/*/*.v $(MIPI)/*.v $(MIPI)/*/*.v \
	$(INIT)/*.v $(ROOT)/rtl/video_source/*.v)) $(REG_0)
PLL_MODEL = $(MODELS)/rpll_model.v
LOCAL_IO = $(addprefix $(MODELS)/,clock_ddr/primitives_model.v oser8_model.v dphy_pads/primitives_model.v)
ifdef GOWIN_SIM
IO_MODELS = $(BUILD_DIR)/gowin_io.v
VENDOR_DEFINE = -DGOWIN_VENDOR_SIM
SIM_LIB = gowin
else
IO_MODELS = $(LOCAL_IO)
SIM_LIB = local
endif
TB_TOP = mipi_tx_TB
TB = ../mipi_tx/$(TB_TOP).v
ifeq ($(SUPERVISED),1)
OSC_HZ ?= 25000000
SUPERVISOR_MODEL = $(MODELS)/osc_model.v
SUPERVISOR_DEPS = $(CHECKS)/supervised_link.vh $(SUPERVISOR_MODEL)
SUPERVISOR_FLAGS = -DPHY_SUPERVISED -P$(TB_TOP).OSC_HZ=$(OSC_HZ)
TB_EXEC = $(BUILD_DIR)/supervised_$(SIM_LIB)_$(INIT_HZ)_$(SIM_DELAY)_$(OSC_HZ).out
FST = $(BUILD_DIR)/phy_supervisor.fst
PROBE_PARAM = -set SUPERVISED 1
ROUTE_SDC = $(PROBES)/phy_supervisor/route_probe.sdc
else
TB_EXEC = $(BUILD_DIR)/pads_$(SIM_LIB)_$(INIT_HZ)_$(SIM_DELAY).out
FST = $(BUILD_DIR)/phy_integration.fst
ROUTE_SDC = $(PROBES)/phy/route_probe.sdc
endif
VERIFY = PYTHONPATH="$(ROOT)" $(PYTHON) -B -m tools.probes.dphy_pads.verify_route

.DELETE_ON_ERROR:
.PHONY: test test-phase sim wave synth route route-direct route-delay audit audit-direct audit-delay
.SECONDARY: $(BUILD_DIR)/direct/probe.json $(BUILD_DIR)/delay/probe.json

test: $(TB_EXEC)
	cd "$(BUILD_DIR)" && $(VVP) "$(notdir $(TB_EXEC))" "+init_hex=$(INIT_HEX)"

test-phase: $(BUILD_DIR)/phase_$(SIM_LIB).out
	cd "$(BUILD_DIR)" && $(VVP) "$(notdir $<)"

$(BUILD_DIR)/phase_$(SIM_LIB).out: clock_data_phase_TB.v $(RTL) $(PLL_MODEL) $(IO_MODELS) Makefile
	mkdir -p "$(@D)"
	$(IVERILOG) -g2012 -Wall -Wno-timescale $(VENDOR_DEFINE) -s clock_data_phase_TB \
		-o "$@" $< $(PHY)/clock_gen.v \
		$(PHY)/clock_ddr.v $(PHY)/hs_serializer.v $(PLL_MODEL) $(IO_MODELS)

sim: $(TB_EXEC)
	cd "$(BUILD_DIR)" && $(VVP) "$(notdir $(TB_EXEC))" -fst "+init_hex=$(INIT_HEX)" +waves
	$(MAKE) wave

wave:
	@test -s "$(FST)" || { echo "Faltan ondas en $(FST). Ejecuta make sim."; exit 1; }
	$(GTKWAVE) "$(FST)"

$(ROM): $(INIT_HEX) $(ROOT)/tools/rom/gen_init_mem_table.py $(INIT_SIM)/Makefile
	$(MAKE) -C "$(INIT_SIM)" rom BUILD_DIR="$(abspath $(@D))"

ifdef GOWIN_SIM
# Mantener la rPLL del banco para poder inyectar una pérdida sin bajar LOCK.
$(BUILD_DIR)/gowin_io.v: $(GOWIN_SIM) Makefile
	mkdir -p "$(@D)"
	awk '/^`timescale/ {print; next} \
		/^[[:space:]]*module[[:space:]]/ {copy = ($$2 ~ /^(GSR|OSER8|OSER4|CLKDIV|IODELAY|TBUF|TLVDS_TBUF)(\(|$$)/)} \
		copy {print} /^[[:space:]]*endmodule/ {copy = 0}' "$<" > "$@"
endif

$(TB_EXEC): $(TB) $(CHECKS)/check_hs_pads.vh $(RTL) $(ROM) $(PLL_MODEL) $(IO_MODELS) $(SUPERVISOR_DEPS) Makefile
	mkdir -p "$(@D)"
	$(IVERILOG) -g2012 -Wall -Wno-timescale -DPHY_GOWIN $(VENDOR_DEFINE) \
		-I"$(dir $(ROM))" -I"$(CHECKS)" -s $(TB_TOP) -P$(TB_TOP).INIT_HZ=$(INIT_HZ) \
		-P$(TB_TOP).DELAY=$(SIM_DELAY) $(SUPERVISOR_FLAGS) \
		-o "$@" $(TB) $(RTL) $(PLL_MODEL) $(IO_MODELS) $(SUPERVISOR_MODEL)

synth: $(BUILD_DIR)/direct/probe.json $(BUILD_DIR)/delay/probe.json
$(BUILD_DIR)/direct/probe.json: DELAY=0
$(BUILD_DIR)/delay/probe.json: DELAY=1
# La inferencia SP para la ROM de init invierte CLK_BYTE con LUT en P&R.
# Mantener la ROM en lógica en esta sonda para conservar la red de reloj.
$(BUILD_DIR)/direct/probe.json $(BUILD_DIR)/delay/probe.json: $(RTL) $(PROBE) $(ROM) Makefile
	mkdir -p "$(@D)"
	$(YOSYS) -Q -q -l "$(@D)/synth.log" \
		-p 'read_verilog -I$(dir $(ROM)) $(RTL) $(PROBE); chparam -set DELAY $(DELAY) $(PROBE_PARAM) route_probe; synth_gowin -family gw2a -nobram -top route_probe -json "$@"'

route: route-direct route-delay
route-direct: $(BUILD_DIR)/direct/probe_routed.json
	$(VERIFY) "$(BUILD_DIR)/direct" direct --phy-prefix link.
route-delay: $(BUILD_DIR)/delay/probe_routed.json
	$(VERIFY) "$(BUILD_DIR)/delay" delay --phy-prefix link.

audit: audit-direct audit-delay
audit-direct: $(BUILD_DIR)/direct/probe_routed.json
	$(VERIFY) "$(BUILD_DIR)/direct" direct --phy-prefix link. --fuses
audit-delay: $(BUILD_DIR)/delay/probe_routed.json
	$(VERIFY) "$(BUILD_DIR)/delay" delay --phy-prefix link. --fuses

$(BUILD_DIR)/%/probe_routed.json: $(BUILD_DIR)/%/probe.json $(CST) $(ROUTE_SDC)
	$(NEXTPNR) --device GW2AR-LV18EQ144PC8/I7 --vopt family=GW2A-18C \
		--vopt cst=$(CST) --vopt disable_gp_clock_routing \
		--sdc $(ROUTE_SDC) --json "$<" --write "$@" --log "$(@D)/probe.log" \
		--report "$(@D)/timing.json" --detailed-timing-report
