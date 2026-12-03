.DEFAULT_GOAL := build
.DELETE_ON_ERROR:

BUILD ?= build
OUT := $(abspath $(BUILD))
HW := $(OUT)/gateware
TOP := $(HW)/fpgbc
BITSTREAM := $(OUT)/fpgbc.fs

PYTHON ?= python
YOSYS ?= yosys
NEXTPNR ?= yowasp-nextpnr-himbaechel-gowin

PHY := rtl/phy
MIPI := rtl/mipi_tx
CAPTURE := rtl/init_sequencer/init_mem.hex
ROM := $(HW)/init_mem_table.vh
VIDEO_IMAGE := rtl/video_source/video_image.hex
BACKGROUND := $(HW)/background_rgb.hex
SPRITE_ROMS := sprite_pattern.hex sprite_fixed_pattern.hex sprite_cannon.hex
VIDEO_ROMS := $(SPRITE_ROMS) hud_font.hex
TARGET := gateware/targets/fpgbc.py
AUDIT := $(wildcard tools/audit/*.py) tools/probes/dphy_pads/verify_route.py

# El orden de lectura de Yosys forma parte de la reproducción del bitstream.
REG := $(MIPI)/reg_0.v
# El lector se elabora en sus bancos de prueba hasta conectarlo al SoC.
FRAMEBUFFER_RTL := $(sort $(wildcard rtl/video_source/ppu_framebuffer_*.v))
PPU_RTL := $(filter-out $(FRAMEBUFFER_RTL) $(wildcard rtl/video_source/ppu_psram_*.v),$(sort $(wildcard rtl/video_source/ppu_*.v)))
LINE_BUFFER_RTL := rtl/video_source/dsi_line_buffer.v
SCENE_RTL := $(filter-out $(LINE_BUFFER_RTL) rtl/video_source/ppu_%.v,$(sort $(wildcard rtl/video_source/*.v)))
RTL := $(addprefix $(PHY)/,phy.v clock_ddr.v clock_gen.v dphy_pads.v hs_serializer.v) \
	$(sort $(wildcard $(PHY)/*/*.v)) \
	$(filter-out $(REG),$(sort $(wildcard $(MIPI)/*.v))) \
	$(sort $(wildcard $(MIPI)/*/*.v)) \
	$(sort $(wildcard rtl/init_sequencer/*.v)) \
	$(SCENE_RTL) \
	$(REG) rtl/board/board_control.v rtl/board/panel_startup.v

.PHONY: build configure-gowin test sim wave clean help
build: $(BITSTREAM) $(BITSTREAM).review.json
	@echo "Bitstream: $(BITSTREAM)"

configure-gowin: build
	openFPGALoader --cable ft232RL --pins TXD:CTS:RTS:RXD --freq 1000000 \
		--write-sram --bitstream "$(BITSTREAM)"

$(ROM): $(CAPTURE) tools/rom/gen_init_mem_table.py Makefile
	@mkdir -p "$(@D)"
	$(PYTHON) tools/rom/gen_init_mem_table.py "$@" --capture "$<"

$(BACKGROUND): $(VIDEO_IMAGE) tools/rom/gen_background_rom.py
	@mkdir -p "$(@D)"
	$(PYTHON) tools/rom/gen_background_rom.py "$<" "$@"

$(OUT)/sim/background_rgb.hex: $(BACKGROUND)
	@mkdir -p "$(@D)"
	cp "$<" "$@"

$(OUT)/sim/video_image.hex: $(VIDEO_IMAGE)
	@mkdir -p "$(@D)"
	cp "$<" "$@"

$(addprefix $(HW)/,$(VIDEO_ROMS)): $(HW)/%: rtl/video_source/%
	@mkdir -p "$(@D)"
	cp "$<" "$@"

$(addprefix $(OUT)/sim/,$(VIDEO_ROMS)): $(OUT)/sim/%: rtl/video_source/%
	@mkdir -p "$(@D)"
	cp "$<" "$@"

$(TOP).v $(TOP).ys $(TOP).cst &: $(TARGET) gateware/platforms/fpgbc.py $(RTL) \
		$(sort $(dir $(RTL))) Makefile pixi.lock
	$(PYTHON) -B -m gateware.targets.fpgbc "$(HW)" $(RTL)

$(TOP).json: $(TOP).v $(TOP).ys $(ROM) $(BACKGROUND) $(addprefix $(HW)/,$(VIDEO_ROMS))
	@echo "Síntesis: $(HW)/synth.log"
	cd "$(HW)" && $(YOSYS) -Q -q -l synth.log -s "$(@F:.json=.ys)"

$(TOP).sdc: constraints/fpgbc.sdc
	@mkdir -p "$(@D)"
	cp "$<" "$@"

$(TOP)_routed.json: $(TOP).json $(TOP).cst $(TOP).sdc
	@echo "Enrutado: $(HW)/route.log"
	cd "$(HW)" && $(NEXTPNR) -q --device GW2AR-LV18EQ144PC8/I7 \
		--vopt family=GW2A-18C --vopt cst=fpgbc.cst --vopt disable_gp_clock_routing \
		--sdc fpgbc.sdc --json fpgbc.json \
		--write "$(@F)" --log route.log --report timing.json

# Publicar el .fs solo después de auditar rutas, fusibles y lectura del candidato.
$(BITSTREAM) $(BITSTREAM).review.json &: $(TOP)_routed.json $(AUDIT)
	@stage=$$(mktemp -d "$(OUT)/.pack.XXXXXX") && \
		trap 'rm -f "$$stage/fpgbc.fs" "$$stage/fpgbc.fs.review.json"; rmdir "$$stage"' EXIT && \
		$(PYTHON) -B -m tools.audit.audit_bitstream "$(HW)" --output "$$stage/fpgbc.fs" && \
		mv "$$stage/fpgbc.fs.review.json" "$(BITSTREAM).review.json" && \
		mv "$$stage/fpgbc.fs" "$(BITSTREAM)"

include sim/Makefile
include gateware/targets/psram_scanout.mk
include gateware/targets/fpgbc_soc.mk

clean:
	rm -rf -- "$(HW)" "$(SIM_OUT)" "$(SOC_OUT)"
	rm -f -- "$(BITSTREAM)" "$(BITSTREAM).review.json"

help:
	@echo "make build                  genera build/fpgbc.fs (objetivo por defecto)"
	@echo "make configure-gowin        carga el bitstream vigente en SRAM"
	@echo "make test                   ejecuta la regresión funcional"
	@echo "make sim MODULE=lp_tx       ejecuta un banco y genera ondas"
	@echo "make wave MODULE=lp_tx      abre sus ondas en GTKWave"
	@echo "make clean                  borra los productos de este flujo"
	@echo "make help                   muestra esta ayuda"
	@echo "make soc [SOC_VIDEO=...]    SoC LiteX: colorbars (defecto) o framebuffer"
	@echo "make soc-load               carga ese bitstream en SRAM"
	@echo "make soc-test               simula el enlace LiteX (barras y framebuffer)"
	@echo "Módulos: $(MODULES)"
