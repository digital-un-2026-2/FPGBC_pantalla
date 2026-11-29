IVERILOG ?= iverilog
VVP ?= vvp
GTKWAVE ?= gtkwave
YOSYS ?= yosys
NEXTPNR ?= yowasp-nextpnr-himbaechel-gowin
PYTHON ?= python3
ROOT := $(abspath ../../..)
BUILD_DIR ?= $(ROOT)/build/hs_serializer
LOCAL_MODEL = $(ROOT)/sim/models/oser8_model.v
OSER_MODEL ?= $(LOCAL_MODEL)
PHY = $(ROOT)/rtl/phy
RTL = $(PHY)/hs_serializer.v
TB_TOP = hs_serializer_TB
TB = $(TB_TOP).v $(OSER_MODEL)
VENDOR_DEFINE = $(if $(filter $(LOCAL_MODEL),$(OSER_MODEL)),,-DGOWIN_VENDOR_SIM)
FST = $(BUILD_DIR)/$(TB_TOP).fst
PROBE_DIR = $(ROOT)/tools/probes/hs_serializer
PROBE = $(PROBE_DIR)/route_probe.v $(PHY)/clock_gen.v

.DELETE_ON_ERROR:
.PHONY: test sim wave compile synth route
test: compile
	cd "$(BUILD_DIR)" && $(VVP) $(TB_TOP).out

sim: compile
	cd "$(BUILD_DIR)" && $(VVP) $(TB_TOP).out -fst +waves
	$(MAKE) wave

wave:
	@test -s "$(FST)" || { echo "Faltan ondas en $(FST). Ejecuta make sim."; exit 1; }
	$(GTKWAVE) "$(FST)"

compile: $(BUILD_DIR)/$(TB_TOP).out

$(BUILD_DIR)/$(TB_TOP).out: $(TB) $(RTL) Makefile
	mkdir -p "$(BUILD_DIR)"
	$(IVERILOG) -g2012 -Wall -Wno-timescale $(VENDOR_DEFINE) -s $(TB_TOP) -o "$@" $(TB) $(RTL)

synth: $(BUILD_DIR)/probe.json

$(BUILD_DIR)/probe.json: $(RTL) $(PROBE) Makefile
	mkdir -p "$(BUILD_DIR)"
	$(YOSYS) -Q -q -l "$(BUILD_DIR)/synth.log" \
		-p 'read_verilog $(RTL) $(PROBE); synth_gowin -family gw2a -top route_probe -json "$@"'

route: synth
	$(NEXTPNR) --device GW2AR-LV18EQ144PC8/I7 --vopt family=GW2A-18C \
		--vopt cst=$(PROBE_DIR)/route_probe.cst --vopt disable_gp_clock_routing \
		--sdc $(PROBE_DIR)/route_probe.sdc --json "$(BUILD_DIR)/probe.json" \
		--write "$(BUILD_DIR)/probe_routed.json" --log "$(BUILD_DIR)/probe.log" \
		--report "$(BUILD_DIR)/timing.json" --detailed-timing-report
	$(PYTHON) $(PROBE_DIR)/verify_route.py "$(BUILD_DIR)"
