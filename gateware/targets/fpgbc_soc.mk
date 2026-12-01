# SoC LiteX (gateware/targets/fpgbc_soc.py). Mismo entorno que psram_scanout.mk:
# LiteX con GowinHyperRAM, Yosys y nextpnr-himbaechel de FPGBC_digital_UN.
SOC_VIDEO ?= colorbars
SOC_TIMINGS ?= $(if $(filter colorbars,$(SOC_VIDEO)),720x720@63Hz,360x360@63Hz)
SOC_SEED ?= 1
SOC_BUILD ?= build/soc-$(SOC_VIDEO)
SOC_OUT := $(abspath $(SOC_BUILD))
SOC_HW := $(SOC_OUT)/gateware
SOC_TOP := $(SOC_HW)/fpgbc_soc
SOC_FS := $(SOC_OUT)/fpgbc_soc_$(SOC_VIDEO).fs
SOC_GATEWARE := gateware/targets/fpgbc_soc.py gateware/cores/video_mipi.py \
	gateware/cores/hyperram.py gateware/platforms/fpgbc.py gateware/targets/fpgbc_soc.mk
SOC_RTL := $(shell find rtl -name '*.v') $(CAPTURE) rtl/init_sequencer/init_mem_table.vh
SOC_SIM := $(SOC_OUT)/sim
SOC_SIM_RTL := $(sort $(wildcard $(MIPI)/*.v $(MIPI)/*/*.v)) $(LINE_BUFFER_RTL)

.PHONY: soc soc-load soc-test
.SECONDARY: $(SOC_SIM)/video_bars.v $(SOC_SIM)/video_fb.v
soc: $(SOC_FS)
	@echo "Bitstream SoC ($(SOC_VIDEO), $(SOC_TIMINGS)): $<"

soc-load: $(SOC_FS)
	openFPGALoader --cable ft232RL --pins TXD:CTS:RTS:RXD --freq 1000000 \
		--write-sram --bitstream "$<"

$(SOC_TOP).v $(SOC_TOP).ys $(SOC_TOP).cst &: $(SOC_GATEWARE) $(SOC_RTL)
	$(PSRAM_PYTHON) -B -m gateware.targets.fpgbc_soc "$(SOC_OUT)" \
		--video $(SOC_VIDEO) --video-timings $(SOC_TIMINGS)

$(SOC_TOP).json: $(SOC_TOP).v $(SOC_TOP).ys rtl/init_sequencer/init_mem_table.vh
	cd "$(SOC_HW)" && $(PSRAM_YOSYS) -Q -q -l synth.log -s fpgbc_soc.ys

# Con PSRAM, los puertos SiP escalares se renombran a [0] como en psram_sip.ys.
$(SOC_TOP)_pnr.json: $(SOC_TOP).json gateware/targets/soc_sip.ys
ifeq ($(SOC_VIDEO),framebuffer)
	cd "$(SOC_HW)" && $(PSRAM_YOSYS) -Q -q -s "$(abspath gateware/targets/soc_sip.ys)"
else
	cp "$<" "$@"
endif

$(SOC_TOP).sdc: constraints/fpgbc_soc.sdc
	@mkdir -p "$(@D)"
	cp "$<" "$@"

$(SOC_TOP)_routed.json: $(SOC_TOP)_pnr.json $(SOC_TOP).cst $(SOC_TOP).sdc
	cd "$(SOC_HW)" && $(PSRAM_NEXTPNR) -q --device GW2AR-LV18EQ144PC8/I7 \
		--vopt family=GW2A-18C --vopt cst=fpgbc_soc.cst --vopt disable_gp_clock_routing \
		--sdc fpgbc_soc.sdc --json "$(notdir $<)" --seed "$(SOC_SEED)" \
		--write "$(@F)" --log route.log --report timing.json --detailed-timing-report

$(SOC_FS): $(SOC_TOP)_routed.json
	$(PSRAM_PACK) -d GW2A-18C -o "$@" "$<"

# Enlace LiteX en simulación: VTG + barras/framebuffer + búfer + mipi_tx.
# Yosys normaliza la salida de Migen (lee en sus always @(*) lo que asigna).
soc-test: $(SOC_SIM)/bars.vvp $(SOC_SIM)/fb.vvp
	cd "$(SOC_SIM)" && $(VVP) -N bars.vvp +frames=2 && $(VVP) -N fb.vvp +frames=2

$(SOC_SIM)/video_%.v: sim/integration/litex_video/export_video.py $(SOC_GATEWARE)
	@mkdir -p "$(@D)"
	PYTHONPATH=. $(PSRAM_PYTHON) -B $< "$@.raw" $(if $(filter bars,$*),colorbars,framebuffer)
	$(PSRAM_YOSYS) -Q -q -p 'read_verilog "$@.raw"; proc; opt; write_verilog -noattr "$@"'

$(SOC_SIM)/%.vvp: $(SOC_SIM)/video_%.v sim/integration/litex_video/litex_video_TB.v $(SOC_SIM_RTL)
	$(IVERILOG) -g2012 -Wall -Wno-timescale -Wno-implicit-dimensions -s litex_video_TB \
		-Plitex_video_TB.FRAMEBUFFER=$(if $(filter bars,$*),0,1) -o "$@" \
		sim/integration/litex_video/litex_video_TB.v "$<" $(SOC_SIM_RTL)
