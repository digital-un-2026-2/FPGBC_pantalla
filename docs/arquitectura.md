# Arquitectura del transmisor

[Inicio](../README.md) · [Temporización y protocolo](temporizacion_dsi.md)

El [top `fpgbc`](../gateware/targets/fpgbc.py) conecta los bloques Verilog
mediante instancias Migen. El
[diagrama general editable](diagrams/fpgbc.drawio) muestra los caminos de
datos, las peticiones del enlace y los controles de placa. Se conserva la
división de la [arquitectura académica](https://github.com/cicamargoba/digital_UN/tree/main/basic_circuits/test_peripherals/rtl/cores/MIPI_LCD/Docs):
ROM y fuente de vídeo externas a `mipi_tx`; dentro del transmisor,
arbitraje, motor LP, empaquetador HS e interfaz al PHY. La implementación
de placa añade el encuadre en `link_fsm` y concreta el PHY en primitivas Gowin.

El dominio principal es `CLK_BYTE`. Las FSM de transmisión toman decisiones
en ↑ y sus contadores de fase y registros de datos se actualizan en ↓.
Un consumidor en ↓ toma el dato estable **antes** de ese flanco. `RST_BYTE`
debe cubrir ambos flancos en los bloques síncronos; `RESET` reinicia la PLL
e `ISO` gobierna el aislamiento de pads.

## Fuentes de datos

### INIT_SEQUENCER — comandos de panel

[`init_sequencer`](../rtl/init_sequencer/init_sequencer.v) recorre
[`init_mem.hex`](../rtl/init_sequencer/init_mem.hex) por dirección. Cada
entrada de 11 bits contiene `{OP, LAST, ARG}`: `BYTE` contiene un byte DSI,
`WAIT` indica el cierre del paquete y su pausa, y `END` termina la secuencia.
`INIT_LAST` marca `WAIT`; el último `BYTE` aún lleva `INIT_LAST=0`.

La FSM solicita un paquete con `INIT_REQ`, mantiene el primer byte hasta
la admisión por `INIT_READY` y avanza la ROM por cada `INIT_NEXT` de `lp_tx`.
Al llegar a `WAIT` mantiene la dirección hasta `INIT_DONE_TX`; entonces
carga el temporizador de milisegundos (`PHASE`, `MS_LEFT`). `PREPARE_CLK`
pulsa al empezar el último milisegundo de la última espera. Al leer `END`,
`INIT_DONE` queda activo hasta reset y habilita la fuente de vídeo.

### VIDEO_SOURCE — payload de píxeles

[`video_source`](../rtl/video_source/video_source.v) ofrece una línea mediante
`VID_REQ` y `VID_LINE_RDY` cuando `INIT_DONE=1` y `ADDR=0`. `VID_RD` consume
una palabra de 16 bits en ↓; sin lectura, la posición se conserva. `ADDR`
recorre 1080 palabras y `RGB_PHASE` recorre tres fases por cada dos píxeles.
[`color_bars`](../rtl/video_source/color_bars.v) calcula ocho barras de 90
píxeles, por comparaciones de dirección. En orden D0/D1, dos píxeles se
emiten como `(R0,G0)`, `(B0,R1)`, `(G1,B1)`. El contador vuelve a cero al
terminar el payload; el encuadre y las cabeceras se generan en `mipi_tx`.

## MIPI_TX — control y datapath DSI

[`mipi_tx`](../rtl/mipi_tx/mipi_tx.v) conecta cuatro bloques sin estado propio.
El [diagrama interno](diagrams/MIPI_TX.drawio) muestra ambos caminos hacia
`phy_if` y los retornos de control.

| Bloque | Responsabilidad e interfaz |
|---|---|
| [`LINK_FSM`](../rtl/mipi_tx/link_fsm/link_fsm.v) | En `LINE_WAIT`, con `READY && LOCK`, admite primero LP si hay `INIT_REQ`; en su defecto admite vídeo si hay `VID_REQ && VID_LINE_RDY`. Inicia `LP_TX` o `HS_PACKER`, selecciona la salida de `PHY_IF` y emite `CLK_REQ`/`HS_REQ`. Un contador reutilizado carga `N−1` en el primer ↓ de cada fase temporizada. `PK_DONE` da paso al drenaje y cierre; el reposo compensa la diferencia entre ráfagas cortas y activas. |
| [`FRAME_TIMING`](../rtl/mipi_tx/frame_timing/frame_timing.v) | Dentro de `LINK_FSM`. En el ↓ del inicio de `LP01`, `BURST_START` registra el `BURST_KIND` del índice vigente y hace avanzar el contador de línea. El descriptor se conserva durante la ráfaga. Véase el [datapath de encuadre](diagrams/FRAME_TIMING.drawio). |
| [`LP_TX`](../rtl/mipi_tx/lp_tx/lp_tx.v) | `LP_START` inicia `ENTRY → CMD → DATA → EXIT`. El divisor genera un tick por símbolo; el contador de bit alterna marca y espacio y desplaza el byte LSB primero. El selector `0x87` se genera una vez por paquete; `INIT_NEXT` confirma solo cargas de la ROM. `LP_DONE` confirma el regreso a LP11, tras un tick de resguardo. |
| [`HS_PACKER`](../rtl/mipi_tx/hs_packer/hs_packer.v) | A partir de `PK_START` cuenta las palabras de la ráfaga seleccionada por `BURST_KIND`. En una línea activa consume el prefijo, la cabecera RGB, el payload, su CRC y EoTp. `VID_RD` solo está activo durante el payload RGB y habilita asimismo el CRC (semilla `0xFFFF`, polinomio reflejado `0x8408`, D0 antes de D1, sin XOR final). `PK_DONE` indica que la última palabra ya se registró en `PHY_IF`. |
| [`PHY_IF`](../rtl/mipi_tx/phy_if/phy_if.v) | Registra en ↓ los símbolos `LP_P`/`LP_N` de D0 y D1, y `HS_BYTE0`/`HS_BYTE1`. Selecciona reposo LP11, LPDT en D0, LP forzado en ambos carriles o HS. En HS inserta `0xB8` por carril al inicio; luego entrega `WORD[7:0]` a D0 y `WORD[15:8]` a D1. La habilitación de drivers pertenece al PHY. |

## PHY — relojes, serialización y pads

[`phy`](../rtl/phy/phy.v) conecta el datapath Gowin y devuelve `CLK_BYTE`,
`LOCK_RAW`, `LOCK`, `READY` e `ISO`. El
[diagrama del PHY](diagrams/PHY.drawio) separa control y datos.

- [`CLOCK_GEN`](../rtl/phy/clock_gen.v): la `rPLL` genera `CLK_HS` y su
  salida dividida `CLK_BYTE`. Los relojes internos no se conmutan con las
  peticiones de enlace.
- [`PHY_CTRL_GOWIN`](../rtl/phy/phy_ctrl/phy_ctrl_gowin.v): dos FSM separan
  el reloj (`C_SAFE → C_LP → C_ENTRY → C_RUN`) de los datos
  (`D_SAFE → D_LP → D_ENTRY/D_PREP → D_ZERO → D_WORD → D_TRAIL → D_RELEASE`).
  Las peticiones y mandos de drivers se registran en ↓; las FSM avanzan en
  ↑. `READY` exige lock cualificado, la guarda inicial de LP11 ya cumplida
  y datos sin reserva. La primera ráfaga usa un tiempo de preparación; las
  siguientes reutilizan el reloj en `C_RUN`. Una secuencia de peticiones
  incompatible con la admisión HS enclava un fallo de protocolo hasta reset.
- [`HS_SERIALIZER`](../rtl/phy/hs_serializer.v): uno por carril de datos.
  Captura el byte registrado en el siguiente ↓; `OSER8` carga en ↑ de
  `CLK_BYTE` y emite por ambos flancos de `CLK_HS`, LSB primero. Guarda
  `LAST_BIT` para emitir su complemento durante el trail. Al bajar
  `HS_REQ` aún captura la última palabra pendiente.
- [`CLOCK_DDR`](../rtl/phy/clock_ddr.v): `CLKDIV` divide `CLK_HS` por dos
  para `OSER4`; el patrón alternante genera el reloj reenviado después de
  la fase HS-0. Un `IODELAY` estático ajusta su fase antes del buffer HS.
- [`DPHY_PADS`](../rtl/phy/dphy_pads.v): controla `OEN` por grupo (datos o
  reloj). En modo símbolo conduce solo LP; en modo polarización conduce
  LP00 por las resistencias y permite habilitar el diferencial. Una
  petición simultánea de símbolo LP y HS aísla el grupo; `ISO` deshabilita
  todas las salidas incluso sin flancos de reloj.

`panel_startup` puede sustituir los símbolos LP de los tres pares; `phy`
registra esa selección en ↓ y solo la aplica en modo símbolo. En operación
normal, el par de reloj LP toma `LP_CLK_PN` de `phy_ctrl_gowin`.

## Arranque y recuperación de placa

- [`PANEL_STARTUP`](../rtl/board/panel_startup.v): en `CLK_BYTE` espera
  `LP_DRIVEN`, temporiza el evento LP y el preámbulo y cede el enlace con
  `INIT_ENABLE`. En paralelo, una FSM en `CLK_REF` genera `PANEL_CTRL`
  y la recuperación posterior al pulso. Niveles registrados y sincronizados
  cruzan entre las FSM. El top bloquea `INIT_REQ`/`INIT_READY` hasta la
  cesión; `RST_BYTE || ISO` aborta el prearranque.
- [`BOARD_CONTROL`](../rtl/board/board_control.v): forma `RST_SUP` a partir
  del pulsador activo bajo y de 16 ciclos de reset de arranque. Sincroniza
  `INIT_DONE` hacia `CLK_REF` para activar la retroiluminación. Con
  `RST_SUP`, `RST_BYTE` o `ISO` el backlight se apaga sin esperar relojes.
- [`PHY_SUPERVISOR`](../rtl/phy/phy_supervisor/phy_supervisor.v): usa un
  oscilador independiente y pruebas REQ/ACK de actividad en `CLK_REF`
  y `CLK_BYTE`; un ACK requiere flancos en el dominio vigilado. En
  `WAIT_REF` mantiene la PLL en reset; en `ACQUIRE` espera actividad y lock
  estables; en `ENABLED` permite el rearme tras un par ↑/↓ válido en
  byte. Una pérdida de reloj devuelve el supervisor a `WAIT_REF`; una
  pérdida de lock con relojes activos vuelve a `ACQUIRE`. `RST_LINK`
  está a cero en el top. El corte descarta la transacción en curso; el
  rearme vuelve a ejecutar el prearranque y la ROM desde el principio.
