# Desarrollo y simulación

[Inicio](../README.md) · [Arquitectura](arquitectura.md) ·
[Temporización y protocolo](temporizacion_dsi.md)

## Dónde cambiar el circuito

- Integración y pinout: [`gateware/targets/fpgbc.py`](../gateware/targets/fpgbc.py)
  conecta el RTL; [`gateware/platforms/fpgbc.py`](../gateware/platforms/fpgbc.py)
  define pines y estándares, y las restricciones de reloj se toman de
  [`constraints/fpgbc.sdc`](../constraints/fpgbc.sdc).
- Comandos: la fuente de la tabla generada es
  [`rtl/init_sequencer/init_mem.hex`](../rtl/init_sequencer/init_mem.hex).
  El [generador de ROM](../tools/rom/gen_init_mem_table.py) valida el hash y
  la longitud de la imagen. Si cambias de panel, revisa también esos
  límites, el contador de dirección y la referencia de los bancos; conserva
  coherentes los bytes, las pausas y los checksums.
- Imagen: cambia [`ppu_test_producer`](../rtl/video_source/ppu_test_producer.v)
  para ajustar el patrón. Un cambio de formato o resolución de salida
  afecta también el contador de lectura, las cabeceras del packer,
  el encuadre y el presupuesto de línea en `link_fsm`.
- PHY: conserva la secuencia de aislamiento, polarización y habilitación
  de cada grupo, así como los contratos de medio ciclo. Si cambias
  entradas, salidas o cruces de reloj, verifica arranque, fallo y rearme
  en los pads modelados y comprueba después la señal en placa.

El [`Makefile` raíz](../Makefile) encadena la generación del bitstream con
`make build`; deja el detalle en `build/gateware/` y el resultado de la
revisión digital junto al bitstream (`build/fpgbc.fs.review.json`). Para
diagnosticar un fallo, consulta los registros de ese directorio.

## Qué comprueba cada nivel

[`sim/Makefile`](../sim/Makefile) asocia `MODULE` con un banco.
`sim/unit/` verifica las interfaces locales; por ejemplo, `lp_tx` revisa
la traducción de bytes a símbolos, `frame_timing` comprueba el encuadre,
y `panel_startup` prueba sus esperas a escala real con dos fases de
referencia. `sim/models/` contiene modelos de primitivas Gowin;
`sim/checks/` contiene las comprobaciones del enlace integrado.

`make test` incluye el banco dirigido `ppu_video_source`, que verifica
los plazos de entrega y las esperas con el transmisor lógico.
El banco integrado
[`mipi_tx`](../sim/integration/mipi_tx/mipi_tx_TB.v) reconstruye tráfico
en los pads modelados, acorta las esperas largas de prearranque y de
inicialización, y comprueba backlight, aislamiento y rearme tras pérdidas
de reloj. Su modo
habitual comprueba el inicio de vídeo; `+full_frames` habilita la
comprobación de dos cuadros completos consecutivos desde los pads:

```sh
make test MIPI_ARGS="+short_waits +check_eye +full_frames +init_hex=$PWD/rtl/init_sequencer/init_mem.hex"
```

La regresión habitual y la extendida se completaron con el RTL de la
configuración funcional. En la extendida se verificaron 743 líneas por
cuadro, 720 ráfagas RGB con CRC por cuadro y 1166 ciclos por línea.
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
