# Desarrollo y simulación

[Inicio](../README.md) · [API gráfica](api_grafica.md) · [Arquitectura](arquitectura.md) ·
[Temporización y protocolo](temporizacion_dsi.md)

## Dónde cambiar el circuito

- Integración y pinout: [`gateware/targets/fpgbc.py`](../gateware/targets/fpgbc.py)
  conecta el RTL de la demo autónoma; [`gateware/targets/fpgbc_soc.py`](../gateware/targets/fpgbc_soc.py)
  y [`gateware/cores/video_scene.py`](../gateware/cores/video_scene.py) exponen
  el motor de escena (`--video scene`) sobre CSRs LiteX para el firmware en C
  ([`sw/gfx.h`](../sw/gfx.h), [`sw/gfx.c`](../sw/gfx.c); ver
  [API gráfica](api_grafica.md)). [`gateware/platforms/fpgbc.py`](../gateware/platforms/fpgbc.py)
  define pines y estándares, y las restricciones de reloj se toman de
  [`constraints/fpgbc.sdc`](../constraints/fpgbc.sdc).
- Comandos: la fuente de la tabla generada es
  [`rtl/init_sequencer/init_mem.hex`](../rtl/init_sequencer/init_mem.hex).
  El [generador de ROM](../tools/rom/gen_init_mem_table.py) valida el hash y
  la longitud de la imagen. Si cambias de panel, revisa también esos
  límites, el contador de dirección y la referencia de los bancos; conserva
  coherentes los bytes, las pausas y los checksums.
- Imagen de la demo autónoma: cambia [`video_image.hex`](../rtl/video_source/video_image.hex).
  Los patrones seleccionables por cada sprite están en
  [`sprite_pattern.hex`](../rtl/video_source/sprite_pattern.hex),
  [`sprite_fixed_pattern.hex`](../rtl/video_source/sprite_fixed_pattern.hex) y
  [`sprite_cannon.hex`](../rtl/video_source/sprite_cannon.hex).
  Cada uno tiene ocho bytes de arriba abajo, con el bit 7 a la izquierda.
  El invasor, el platillo y el cañón salen de los patrones 4, 0 y 1 de
  [`sprite_demo_patterns.mem` de digital_UN](https://github.com/cicamargoba/digital_UN/blob/3527650c134685811e575c253272d3748d832e36/basic_circuits/test_peripherals/rtl/cores/Led_panel_AI_12bpp/sprite_demo_patterns.mem).
  Los bytes pasan de LSB a MSB a la izquierda al importarlos.
  Después de cambiar un patrón, actualiza su máscara esperada en
  [`sprite_reference.vh`](../sim/checks/sprite_reference.vh).
- HUD: [`hud_font.hex`](../rtl/video_source/hud_font.hex) contiene ocho
  bytes por glifo a partir de `ASCII × 8`. La referencia de simulación
  está en [`hud_reference.vh`](../sim/checks/hud_reference.vh).
- Formato y resolución de salida: cualquier cambio afecta el contador de
  lectura, las cabeceras del packer, el encuadre y el presupuesto de línea
  en `link_fsm`.
- PHY: conserva la secuencia de aislamiento, polarización y habilitación
  de cada grupo, así como los contratos de medio ciclo. Si cambias
  entradas, salidas o cruces de reloj, verifica arranque, fallo y rearme
  en los pads modelados y comprueba después la señal en placa.

El [`Makefile` raíz](../Makefile) encadena la generación del bitstream con
`make build`; deja el detalle en `build/gateware/` y el resultado de la
revisión digital junto al bitstream (`build/fpgbc.fs.review.json`). Para
diagnosticar un fallo, consulta los registros de ese directorio.

## Imagen de prueba

`video_image.hex` contiene 1728 palabras hexadecimales de 16 bits: 24 filas
de 24 píxeles RGB888, de izquierda a derecha y de arriba abajo. Por cada
píxel con canales `R`, `G`, `B`, escribe tres palabras: `{G,R} {R,B} {B,G}`.
Por ejemplo, `R=12 G=34 B=56` (en hexadecimal) se escribe `3412 1256 5634`.
El byte bajo va por D0 y el alto por D1. Estas tres palabras envían dos
píxeles iguales. Un color se repite durante 15 pares físicos por línea
y 30 líneas físicas, equivalentes a 5 × 5 posiciones del raster lógico.

`make build` valida las 1728 palabras y los canales repetidos de cada
triplete. Genera `build/gateware/background_rgb.hex` con 576 palabras
`RRGGBB` (24 bits), que carga la ROM durante síntesis. El flujo auditado
implementa la memoria con LUTs. La simulación carga la ROM generada y
lee, por separado, el `video_image.hex` original. El banco `video_source`
compara cada palabra de cuatro cuadros y el inicio del quinto con
la composición esperada. Comprueba las 1080 palabras por línea y las
transiciones de las tres fases de `VID_WORD`, la prioridad en el cruce
de los tres sprites y el negro opaco del sprite prioritario. Escribe
los tres sprites y el HUD por la interfaz local. Verifica un cuadro sin
publicación, la aplicación conjunta desde P0 tras `COMMIT`, la espera si
`COMMIT` coincide con `FRAME_ADVANCE`, una escritura bloqueada y un reset
con publicación pendiente. También revisa el acuse único y los huecos del
HUD sobre un sprite recortado en P0.

## Qué comprueba cada nivel

[`sim/Makefile`](../sim/Makefile) asocia `MODULE` con un banco.
`sim/unit/` verifica las interfaces locales; por ejemplo, `lp_tx` revisa
la traducción de bytes a símbolos, `frame_timing` comprueba el encuadre,
y `panel_startup` prueba sus esperas a escala real con dos fases de
referencia. `sim/models/` contiene modelos de primitivas Gowin;
`sim/checks/` contiene las comprobaciones del enlace integrado.

`make test` incluye los bancos de la escena (`scene_cmd_cdc`, `video_source`,
sprites y HUD), la PPU y el lector de
framebuffer, además de las pruebas Python. `hud_layer` verifica la
orientación, los límites y los 128 códigos ASCII. `ppu_video_source`
verifica los plazos y las esperas con el transmisor lógico. El banco integrado
[`mipi_tx`](../sim/integration/mipi_tx/mipi_tx_TB.v) reconstruye tráfico
en los pads modelados, acorta las esperas largas de prearranque y de
inicialización, y comprueba backlight, aislamiento y rearme tras pérdidas
de reloj. Su modo habitual comprueba `VID_WORD` y decodifica los pads hasta
la primera línea debajo de los sprites al arrancar. También comprueba dos
líneas tras cada rearme. `+full_frames` comprueba dos cuadros completos y las
primeras 156 líneas RGB del tercero, hasta el borde inferior de los sprites:

```sh
make test MIPI_ARGS="+short_waits +check_eye +full_frames +init_hex=$PWD/rtl/init_sequencer/init_mem.hex"
```

La regresión extendida comprueba 743 líneas por cuadro, 720 ráfagas RGB
con CRC por cuadro y 1166 ciclos por línea.
`+check_eye` verifica el muestreo en el modelo digital; no mide el ojo
del enlace en placa. Los registros de las sondas de `clock_gen`,
`clock_ddr` y `dphy_pads` muestran que su enrutado terminó; un resultado
de enrutado por sí solo no verifica todas las comprobaciones específicas
de esas sondas ni sustituye la prueba eléctrica.

## Comparar capturas LP

El [comparador](../tools/capture/compare_lp_captures.py) lee capturas
KVdat suministradas por el desarrollador, con D0_P y D0_N en CH0 y CH1.
Compara los bytes, las pausas y el orden y duración de los estados,
e inventaría los flancos fuera de las ráfagas. Las capturas crudas se
mantienen fuera de Git; sus umbrales y tasas de muestreo limitan la comparación.

```sh
python -B tools/capture/compare_lp_captures.py captura.kvdat referencia.kvdat
pixi run test-captures
```
