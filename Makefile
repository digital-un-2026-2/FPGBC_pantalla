.DEFAULT_GOAL := help
PIXI ?= pixi
EDA := $(if $(filter $(CURDIR),$(PIXI_PROJECT_ROOT)),,$(PIXI) run --locked)

TARGETS := test sim wave synth route audit bitstream
.PHONY: help $(TARGETS)
help:
	@echo "make test       comprueba el enlace en simulación"
	@echo "make sim        genera las ondas de simulación"
	@echo "make wave       abre las últimas ondas"
	@echo "make synth      sintetiza el diseño"
	@echo "make route      coloca y enruta el diseño"
	@echo "make audit      audita el diseño enrutado"
	@echo "make bitstream  genera y audita el bitstream en build/"

# Una sola invocación aunque se pidan varios objetivos con make -j.
$(TARGETS) &:
	+@$(EDA) $(MAKE) --no-print-directory -C gateware $(filter $(TARGETS),$(MAKECMDGOALS)) $(if $(BUILD),BUILD="$(abspath $(BUILD))")
