# Pantalla FPGBC

Transmisor MIPI DSI unidireccional en Verilog para la placa FunnyPlaying
FPGBC con FPGA Gowin GW2AR-LV18EQ144PC8/I7 y LCD de 720 × 720.
Usa una referencia de 40 MHz,
dos carriles de datos y un par de reloj diferencial.

El top LiteX/Migen integra el prearranque del panel, un secuenciador de
comandos LP y una [imagen RGB888 de 24 × 24](rtl/video_source/video_image.hex)
ampliada a 720 × 720, con un invasor, un platillo y un cañón de Space
Invaders (96 × 96 cada uno), y el HUD `PUNTOS:0000`. El invasor rosa
avanza 6 píxeles cada cuatro cuadros.
El banco de vídeo prueba las escrituras locales y
`COMMIT`, que publica sprites y HUD juntos al cambiar de cuadro. La prioridad de
los píxeles opacos es HUD, sprite 0, sprite 1, sprite 2 y fondo. `mipi_tx`
organiza el tráfico LP y las ráfagas de vídeo HS; `phy` gobierna los
drivers de salida, serializa los datos y reenvía el reloj.

## Para el equipo del juego (API gráfica en `FPGBC_digital_UN`)

Si trabajas en el repositorio principal
[`FPGBC_digital_UN`](https://github.com/digital-un-2026-2/FPGBC_digital_UN)
(donde este repo vive como submódulo en `soc/FPGBC_pantalla/`), empieza por la
[guía de la API gráfica (`video_scene`)](docs/api_grafica.md):

- **SoC principal**: ya integra `VideoSceneMIPIDSIPHY` en
  `soc/FPGBC_unal_target.py` con `--video scene` (no requiere PSRAM; genera
  `build/FPGBC_unal_platform/`).
- **Firmware en C**: incluye [`sw/gfx.h`](sw/gfx.h) y [`sw/gfx.c`](sw/gfx.c)
  siguiendo la plantilla de `firmware/test/scene/` (Makefile + `litex_term`)
  para controlar sprites, HUD, sincronización con VSync y **carga dinámica** de
  patrones de sprite, fondo `24 × 24` y fuente del HUD en tiempo de ejecución
  (sin resintetizar la FPGA por cada juego).

## Entorno, compilación y carga

Instala [Pixi](https://pixi.sh/) en Linux x86-64. Desde la raíz:

```sh
pixi install --locked
pixi shell
make build
make configure-gowin
```

`make build` (también `make`) genera `build/fpgbc.fs`.
`make configure-gowin` lo actualiza si hace falta y programa la SRAM
mediante openFPGALoader y un FT232RL. La carga es volátil y no escribe la
flash. Consulta el [cableado](docs/hardware.md#programador) antes de conectar
el programador.

Para cambiar la imagen, edita `rtl/video_source/video_image.hex` y recompila.
Consulta el [formato de las palabras](docs/desarrollo.md#imagen-de-prueba).

## Simulación y mantenimiento

```sh
make test
make sim MODULE=lp_tx
make wave MODULE=lp_tx
make clean
make help
```

`test` ejecuta la regresión sin interfaz gráfica; `sim` ejecuta un banco y
genera ondas en `build/sim/`; `wave` abre las ondas generadas en GTKWave.
`clean` borra los productos del flujo y `help` lista los objetivos y bancos.

## Repositorio

- [`rtl/`](rtl/): transmisor, fuente de vídeo, puente CDC, PHY y control de placa.
- [`gateware/`](gateware/), [`constraints/`](constraints/): integración LiteX/Migen (`fpgbc`, `fpgbc_soc`, `VideoSceneMIPIDSIPHY`), pinout y restricciones.
- [`sw/`](sw/): driver en C (`gfx.h`, `gfx.c`) para el firmware del juego.
- [`sim/`](sim/), [`tools/`](tools/): bancos, modelos y utilidades de desarrollo.

[API gráfica (equipo del juego)](docs/api_grafica.md) ·
[Arquitectura](docs/arquitectura.md) · [Hardware](docs/hardware.md) ·
[Temporización y protocolo](docs/temporizacion_dsi.md) ·
[Desarrollo y simulación](docs/desarrollo.md)
