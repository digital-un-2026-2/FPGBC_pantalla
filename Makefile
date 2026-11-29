.DEFAULT_GOAL := help
PIXI ?= pixi
VARIANT ?= panel
EDA := $(if $(filter $(CURDIR),$(PIXI_PROJECT_ROOT)),,$(PIXI) run --locked)

.PHONY: help test sim wave bitstream
help:
	@echo "make test       comprueba el enlace en simulación"
	@echo "make sim        guarda las ondas en build/$(VARIANT)/"
	@echo "make wave       abre las últimas ondas"
	@echo "make bitstream  genera y audita build/$(VARIANT)/fpgbc_white.fs"
	@echo "VARIANT=panel-capture usa la inicialización LP capturada con el mismo vídeo y PHY"
	@echo "VARIANT=panel-capture-clk mantiene CLK activo durante la sesión de vídeo"
	@echo "VARIANT=panel-capture-2120 mantiene CLK activo y usa líneas de 21,20 µs"
	@echo "VARIANT=panel-capture-early-clk adelanta CLK durante la espera LP final"
	@echo "VARIANT=panel-capture-743 usa cuadros de 743 líneas con el mismo arranque"
	@echo "VARIANT=panel-capture-743-tap24 o panel-capture-743-tap56 cambia solo el retardo de CLK"
	@echo "VARIANT=panel-warm-video omite LPDT para un LCD ya inicializado"
	@echo "VARIANT=panel-capture-743-oser8 reenvía CLK con OSER8 desde CLKOUTP"
	@echo "VARIANT=panel-startup prueba el arranque LP; panel-startup-video prueba el rearme desde HS (solo simulación)"
	@echo "VARIANT=panel-pin26-white o panel-pin26-bars conecta PANEL_CTRL al pin 26"

# Una sola invocación aunque se pidan varios objetivos con make -j.
test sim wave bitstream &:
	+@$(EDA) $(MAKE) --no-print-directory -C gateware $(filter test sim wave bitstream,$(MAKECMDGOALS)) VARIANT="$(VARIANT)" BUILD="$(CURDIR)/build"
