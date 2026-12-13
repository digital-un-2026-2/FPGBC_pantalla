# Arquitectura del transmisor

[Inicio](../README.md) · [API gráfica](api_grafica.md) · [Temporización y protocolo](temporizacion_dsi.md) · [Hardware](hardware.md)

El [top `fpgbc`](../gateware/targets/fpgbc.py) conecta los bloques Verilog
mediante instancias Migen. El
[diagrama general](diagrams/system/FPGBC_TOP.pdf) muestra los caminos de
datos, las peticiones del enlace y los controles de placa. Se conserva la
división de la [arquitectura académica](https://github.com/cicamargoba/digital_UN/tree/main/basic_circuits/test_peripherals/rtl/cores/MIPI_LCD/Docs):
ROM y fuente de vídeo externas a `mipi_tx`; dentro del transmisor,
arbitraje, motor LP, empaquetador HS e interfaz al PHY. La implementación
de placa añade el encuadre en `link_fsm` y concreta el PHY en primitivas Gowin.

El dominio principal es `CLK_BYTE`. Las FSM de transmisión toman decisiones
en ↑ y sus contadores de fase y registros de datos se actualizan en ↓.
Un consumidor en ↓ toma el dato estable **antes** de ese flanco. `RST_BYTE`
debe cubrir ambos flancos en los bloques síncronos y también participa en el
reset asíncrono del serializador. `RESET` reinicia la PLL e `ISO` aísla los pads.

## Diagramas del diseño vigente

Las fuentes editables y los PDF contienen las mismas páginas en el mismo orden.
Convenciones de los [diagramas de digital_UN](https://github.com/cicamargoba/digital_UN/tree/main/basic_circuits/test_peripherals/rtl/cores/MIPI_LCD/Docs):
trazo fino para 1 bit, grueso para buses. En los diagramas con terminales,
un nombre y color repetidos identifican la misma red en la página.

| Subsistema | Módulo y vistas | Draw.io | PDF |
|---|---|---|---|
| Sistema | `FPGBC_TOP`: conexiones, arranque, vídeo y dominios | [Editable](diagrams/system/FPGBC_TOP.drawio) | [PDF](diagrams/system/FPGBC_TOP.pdf) |
| Inicialización | `INIT_SEQUENCER`: CTRL, A_COUNT, D_COUNT, ROM, FSM y flujo | [Editable](diagrams/init_sequencer/INIT_SEQUENCER.drawio) | [PDF](diagrams/init_sequencer/INIT_SEQUENCER.pdf) |
| Demo autónoma | `VIDEO_SOURCE`: raster, ROM de fondo, tabla de tres sprites, HUD y empaquetado RGB888 | [Editable](diagrams/video_source/VIDEO_SOURCE.drawio) | [PDF](diagrams/video_source/VIDEO_SOURCE.pdf) |
| Scanout PPU | `PPU_VIDEO_SOURCE`: búfer por línea, escalado ×2 y empaquetado RGB888 | [Editable](diagrams/video_source/PPU_VIDEO_SOURCE.drawio) | [PDF](diagrams/video_source/PPU_VIDEO_SOURCE.pdf) |
| Transmisor DSI | `MIPI_TX`: conexiones LP y HS | [Editable](diagrams/mipi_tx/MIPI_TX.drawio) | [PDF](diagrams/mipi_tx/MIPI_TX.pdf) |
| Transmisor DSI | `LINK_FSM`: arbitraje, temporizador, FSM y flujo | [Editable](diagrams/mipi_tx/LINK_FSM.drawio) | [PDF](diagrams/mipi_tx/LINK_FSM.pdf) |
| Transmisor DSI | `FRAME_TIMING`: contador, descriptor y secuencia de cuadro | [Editable](diagrams/mipi_tx/FRAME_TIMING.drawio) | [PDF](diagrams/mipi_tx/FRAME_TIMING.pdf) |
| Transmisor DSI | `LP_TX`: divisor, contador, desplazador, FSM y flujo | [Editable](diagrams/mipi_tx/LP_TX.drawio) | [PDF](diagrams/mipi_tx/LP_TX.pdf) |
| Transmisor DSI | `HS_PACKER`: prefijo, cabecera, RGB888, CRC16 y EoTp | [Editable](diagrams/mipi_tx/HS_PACKER.drawio) | [PDF](diagrams/mipi_tx/HS_PACKER.pdf) |
| Transmisor DSI | `PHY_IF`: selección, registros, SoT y temporización de captura | [Editable](diagrams/mipi_tx/PHY_IF.drawio) | [PDF](diagrams/mipi_tx/PHY_IF.pdf) |
| PHY Gowin | `PHY`: conexiones y selección LP de arranque | [Editable](diagrams/phy/PHY.drawio) | [PDF](diagrams/phy/PHY.pdf) |
| PHY Gowin | `CLOCK_GEN`: rPLL y frecuencias | [Editable](diagrams/phy/CLOCK_GEN.drawio) | [PDF](diagrams/phy/CLOCK_GEN.pdf) |
| PHY Gowin | `CLOCK_DDR`: sincronizadores, CLKDIV, OSER4 e IODELAY | [Editable](diagrams/phy/CLOCK_DDR.drawio) | [PDF](diagrams/phy/CLOCK_DDR.pdf) |
| PHY Gowin | `HS_SERIALIZER`: captura, OSER8 y trail | [Editable](diagrams/phy/HS_SERIALIZER.drawio) | [PDF](diagrams/phy/HS_SERIALIZER.pdf) |
| PHY Gowin | `PHY_CTRL_GOWIN`: guarda, datapath y las dos FSM | [Editable](diagrams/phy/PHY_CTRL_GOWIN.drawio) | [PDF](diagrams/phy/PHY_CTRL_GOWIN.pdf) |
| PHY Gowin | `DPHY_PADS`: buffers, polarización y pines | [Editable](diagrams/phy/DPHY_PADS.drawio) | [PDF](diagrams/phy/DPHY_PADS.pdf) |
| Placa | `PANEL_STARTUP`: cruces de dominio, contadores y FSM | [Editable](diagrams/board/PANEL_STARTUP.drawio) | [PDF](diagrams/board/PANEL_STARTUP.pdf) |
| Placa | `BOARD_CONTROL`: reset y backlight | [Editable](diagrams/board/BOARD_CONTROL.drawio) | [PDF](diagrams/board/BOARD_CONTROL.pdf) |
| Placa | `PHY_SUPERVISOR`: vigilancia, FSM, corte y rearme | [Editable](diagrams/board/PHY_SUPERVISOR.drawio) | [PDF](diagrams/board/PHY_SUPERVISOR.pdf) |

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

### PPU_VIDEO_SOURCE — payload de píxeles

[`ppu_video_source`](../rtl/video_source/ppu_video_source.v) recibe RGB565
de un productor de prueba e intercala llenado y lectura de dos bancos.
Cada banco alimenta dos líneas físicas, con cada píxel duplicado en X.
El [diseño de la fuente](ppu_video_source.md) describe los contratos y plazos.

### VIDEO_SOURCE — escena autónoma

[`video_source`](../rtl/video_source/video_source.v) ofrece una línea mediante
`VID_REQ` y `VID_LINE_RDY` cuando `INIT_DONE=1` y `ADDR=0`. `VID_RD` consume
una palabra de 16 bits en ↓; sin lectura, la posición se conserva. `ADDR`
recorre 1080 palabras y `RGB_PHASE` recorre tres fases por cada dos píxeles.
`v_count` genera el raster lógico de 120 × 120: nueve palabras por X
(tres pares físicos) y seis líneas físicas por Y. `LINE_END` cierra cada
línea y tras 720 líneas RGB se vuelve a la primera.
[`background_rom`](../rtl/video_source/background_rom.v) asigna cada bloque
lógico de 5 × 5 a un color de la imagen de 24 × 24.

El raster anuncia `NEXT_PIX_X/Y` durante las nueve palabras de la posición
actual. Dos tablas combinacionales de 7 a 5 bits calculan los cocientes
por 5; una etapa de 10 bits guarda fila y columna, y otra de 10 bits
guarda `NEXT_ADDR = ((2 × fila + fila) << 3) + columna`. Son dos sumas
acotadas y desplazamientos por cableado. Estas etapas separan el mapeo
de la lectura de la ROM de LUTs y aprovechan los nueve ciclos disponibles
sin duplicar el raster.

Cuando `PIX_ADV` confirma el cambio lógico en ↓, la ROM registra el color
siguiente al mismo tiempo que el raster publica la coordenada y `RGB_PHASE=0`.
El TX consume `VID_WORD` anterior a ese flanco.

[`sprite_layer`](../rtl/video_source/sprite_layer.v) usa las coordenadas
actuales `PIX_X/Y` (7 bits sin signo) y el origen `SPR_X/Y` (8 bits con signo).
Calcula `dx/dy` con signo en 9 bits (rango completo −127…255) y comprueba
`0 ≤ dx,dy < 16`. `{SPR_PATTERN[1:0], dy[3:1]}` selecciona una de las 24
filas de ROM: `sprite_pattern.hex` (0), `sprite_fixed_pattern.hex` (1) o
`sprite_cannon.hex` (2). `dx[3:1]` selecciona el bit de izquierda a derecha.
`SPR_OPAQUE` requiere cobertura, `SPR_ENABLE`, patrón válido y un bit a 1;
`SPR_RGB` lleva `SPR_COLOR`, incluso si es negro. Las tres instancias reciben
el mismo `PIX_X/Y`. Cada punto del patrón de 8 × 8 se duplica en ambos ejes
para cubrir una caja de 16 × 16 en el raster lógico, 96 × 96 en el LCD.

[`sprite_table`](../rtl/video_source/sprite_table.v) guarda tres entradas de
43 bits en cada banco (pendiente y visible): X e Y con signo de 8 bits,
`SPR_COLOR[23:0]`, `SPR_PATTERN[1:0]` y `SPR_ENABLE`. En cada ↓ de `CLK_BYTE`
con `SPR_WR = 1`, toma la entrada completa para el pendiente `SPR_ID[1:0]`
(0, 1 o 2; 3 no escribe). Con `SPR_APPLY = 1`, copia en paralelo las tres
entradas pendientes anteriores al flanco al banco visible.

`RST_BYTE` alto en ↓ restaura los tres sprites habilitados, en Y=10:
invasor rosa (X=12, patrón 0), platillo rojo (X=65, patrón 1) y cañón
naranja (X=89, patrón 2).
En placa, `sprite_demo_motion` cuenta pulsos de `FRAME_ADVANCE`. Durante
cada cuarto cuadro, emite `SET_SPRITE` y `COMMIT` para el invasor rosa,
esperando `CMD_READY` para ambas transferencias. En el límite de cuadro
la X visible avanza una posición lógica (6 píxeles del LCD), de 12 a 48
y regresa a 12.

[`hud_layer`](../rtl/video_source/hud_layer.v) ofrece una rejilla de texto de
15 columnas × 15 filas de glifos de 8 × 8 (`PIX_X=0…119`, `PIX_Y=0…119`). Para
mantener compatibilidad total con la API y los bancos de prueba originales de
una sola fila:

- **Fila `0` (`HUD_ROW = 0`, `PIX_Y=0…7`):** conserva dos bancos de 15 registros
  de 8 bits (`PENDING` y `VISIBLE`) que cargan `PUNTOS:0000` seguido de cuatro
  espacios con `RST_BYTE` alto en ↓ de `CLK_BYTE`. Con `HUD_WR = 1` y
  `HUD_ROW = 0`, `HUD_CHAR[7:0]` se escribe en `PENDING[HUD_COL]`; en ↓ con
  `HUD_APPLY = 1`, todo el banco pendiente pasa al visible de forma atómica.
- **Filas `1..14` (`HUD_ROW = 1…14`, `PIX_Y=8…119`):** se almacenan en una
  memoria síncrona `TEXT_MEM[0:255]` (`1` BSRAM SDP indexada por
  `{HUD_ROW, HUD_COL}`) inicializada con espacios (`0x20`). Un registro
  `EXT_HUD_EN` arranca en `0` tras `RST_BYTE` (manteniendo filas `1..14`
  transparentes) y pasa a `1` al recibir la primera escritura válida con
  `HUD_ROW != 0`. Como `v_count` mantiene estables `NEXT_PIX_X/Y` durante nueve
  ciclos de `CLK_BYTE` antes de `PIX_ADV`, `TEXT_RD_CHAR` pre-lee el carácter de
  la celda siguiente en cada ↓ y queda listo ocho ciclos antes de indexar `FONT`.

Para el siguiente píxel, `NEXT_CHAR` selecciona `PENDING`/`VISIBLE` si
`NEXT_PIX_Y[6:3] == 0` o `TEXT_RD_CHAR` si `EXT_HUD_EN = 1` en las filas
`1..14`. Con `{NEXT_CHAR[6:0], NEXT_PIX_Y[2:0]}` se pre-lee un byte de la
memoria `FONT` (inicializada con [`hud_font.hex`](../rtl/video_source/hud_font.hex))
en el flanco ↓ de `CLK_BYTE` cuando `RST_BYTE || PIX_ADV`, registrando
`FONT_ROW` y `CHAR_MSB`.
Además, un puerto de escritura síncrono (`FONT_WR`, `FONT_ADDR[9:0]`,
`FONT_DATA[7:0]`) permite recargar glifos en tiempo de ejecución. Al ser tanto
la lectura como la escritura síncronas en ↓ de `CLK_BYTE`, Yosys infiere una
BSRAM dual-port (`DPX9B`) manteniendo exactamente el mismo alineamiento ciclo a
ciclo que la versión combinacional previa. De forma análoga,
[`background_rom`](../rtl/video_source/background_rom.v) expone `BG_WR`,
`BG_ADDR[9:0]` y `BG_DATA[23:0]` sobre `COLORS` (BSRAM `DPX9B`), y cada
[`sprite_layer`](../rtl/video_source/sprite_layer.v) expone `PAT_WR`,
`PAT_ADDR[4:0]` y `PAT_DATA[7:0]` sobre `PATTERN` (inferido en LUTRAM
`RAM16SDP4`, que en Gowin solo dispone de reloj por flanco ↑). Por esa razón,
`sprite_layer` registra la escritura de `PATTERN` en `posedge CLK_BYTE`: así
las 12 celdas `RAM16SDP4` comparten directamente la red global de `CLK_BYTE`
(sin inversor `LUT1` ni *skew* respecto a `scene_cmd_cdc`/`scene_commit`) y
muestrean `PAT_WR`, `PAT_ADDR` y `PAT_DATA` justo a mitad del ciclo generado en
↓ de `CLK_BYTE` (~9 ns de margen tanto de *setup* como de *hold*).

El bit 7 de `FONT_ROW` es el píxel más a la izquierda; los espacios, los
códigos fuera de ASCII (`CHAR_MSB = 1`) o sin glifo y los bits a cero son
transparentes. `HUD_RGB` es `fff080`. Al cambiar el píxel en ↓, las máscaras de
HUD y sprites se resuelven con `BG_RGB` y `RGB_PHASE` de la misma posición, sin
añadir latencia. La mezcla elige el primer píxel opaco en orden HUD,
sprite 0, sprite 1, sprite 2, fondo; un sprite negro opaco conserva su prioridad.
[`rgb_word_packer`](../rtl/video_source/rgb_word_packer.v) combina `RGB`
con `RGB_PHASE` para generar `{G,R}`, `{R,B}` y `{B,G}`.
Sin `ADV` se mantienen posición, fase y color. El reset síncrono activo
alto carga `COLORS[0]` en ↓, antes de la oferta habilitada por `INIT_DONE`.
A 55 MHz se entrega una palabra por ciclo (110 MB/s durante el payload).
El compositor tiene un ciclo completo entre flancos ↓ (18,18 ns).

#### TOP de publicación de escena

```text
productor ── CMD_VALID, SET_SPRITE, WRITE_HUD, COMMIT,
             WRITE_PAT, WRITE_BG, WRITE_FONT ────────────► scene_commit
          ◄─ CMD_READY, COMMIT_APPLIED ──────────────────┘      ▲
                                                                │
v_count ── FRAME_ADVANCE ───────────────────────────────────────┘
scene_commit ── SPR_WR ────► sprite_table   ◄── SPR_*
             ── HUD_WR ────► hud_layer      ◄── HUD_*
             ── PAT_WR ────► sprite0/1/2    ◄── MEM_ADDR[4:0], MEM_DATA[7:0]
             ── BG_WR  ────► background_rom ◄── MEM_ADDR[9:0], MEM_DATA[23:0]
             ── FONT_WR ───► hud_layer      ◄── MEM_ADDR[9:0], MEM_DATA[7:0]
             ── SCENE_APPLY ┬► SPR_APPLY
                            └► HUD_APPLY
```

[`scene_commit`](../rtl/video_source/scene_commit.v) controla la publicación.
`video_source` integra estos bloques en `CLK_BYTE`. Cada señal de comando,
acuse y control del diagrama es de un bit. Las entradas de datos son
`SPR_ID[1:0]`, `SPR_X/Y[7:0]` con signo, `SPR_COLOR[23:0]`, `SPR_PATTERN[1:0]`,
`SPR_ENABLE`, `HUD_COL[3:0]`, `HUD_CHAR[7:0]`, `MEM_ADDR[9:0]` y
`MEM_DATA[23:0]`. El productor presenta un solo selector de operación con
`CMD_VALID=1` y mantiene selector y datos estables mientras espera, o retira
`CMD_VALID` para cancelar una presentación no aceptada. No hay cola de entradas.

| Condición antes de ↓ | `CMD_READY` | Acción en ↓ |
|---|---:|---|
| `RST_BYTE=1` | 0 | Cancela publicación, limpia `COMMIT_APPLIED` y restaura ambas capas. |
| Publicación pendiente, sin `FRAME_ADVANCE` | 0 | Espera; no acepta comandos. |
| Publicación pendiente, con `FRAME_ADVANCE` | 0 | `SCENE_APPLY` copia ambos bancos pendientes a visibles; libera la espera y registra `COMMIT_APPLIED=1`. |
| Libre, `CMD_VALID=0` | 1 | Ninguna. |
| Libre, `CMD_VALID=1`, `SET_SPRITE` | 1 | Escribe una entrada pendiente de `sprite_table`. |
| Libre, `CMD_VALID=1`, `WRITE_HUD` | 1 | Escribe una columna pendiente del HUD (columna 15: sin efecto). |
| Libre, `CMD_VALID=1`, `COMMIT` | 1 | Marca publicación pendiente, incluso si `FRAME_ADVANCE=1`. |
| Libre, `CMD_VALID=1`, `WRITE_PAT` | 1 | Escribe `MEM_DATA[7:0]` en `PATTERN[MEM_ADDR[4:0]]` de los 3 sprites (dirección `< 24`). |
| Libre, `CMD_VALID=1`, `WRITE_BG` | 1 | Escribe `MEM_DATA[23:0]` en `COLORS[MEM_ADDR]` del fondo (dirección `< 576`). |
| Libre, `CMD_VALID=1`, `WRITE_FONT` | 1 | Escribe `MEM_DATA[7:0]` en `FONT[MEM_ADDR]` de la fuente del HUD (`0..1023`). |
| Libre, `CMD_VALID=1`, ningún selector o varios | 1 | Transfiere sin efecto. |

Hay un bit de publicación pendiente y un registro de salida para el acuse,
que dura un ciclo de reloj. El enable común se evalúa antes de ↓ como
`!RST_BYTE && pendiente && FRAME_ADVANCE`. El raster emite `FRAME_ADVANCE`
cuando se consume la última palabra activa; si se pausa `VID_RD`, no se
publica. El TX toma esa última palabra con la escena anterior. En el mismo
↓ que publica la escena, el raster y el fondo preparan `(0,0)` en fase 0,
por lo que la primera palabra del cuadro nuevo ya usa los atributos nuevos.

```text
Flanco ↓                       fin A   …   fin B   …   fin C
FRAME_ADVANCE                     1           1           1   (antes de ↓)
COMMIT aceptado                   ·           1           ·
Pendiente (antes → después)      0→0         0→1         1→0
SCENE_APPLY (antes de ↓)          0           0           1
COMMIT_APPLIED (después de ↓)     0           0           1   (un ciclo)
Primera palabra tras el límite  anterior    anterior     nueva
```

El banco escribe un movimiento y dos caracteres antes de A sin publicar;
prueba también un `COMMIT` entre límites, además del coincidente de B.
Comprueba que una escritura presentada durante la espera no contamine el lote,
que el reset cancele una solicitud pendiente, y que se mantengan las 1080
lecturas por línea activa, incluido el cambio de cuadro.

#### Puente CDC e integración en el SoC LiteX

Para controlar `video_source` desde una CPU en el dominio `sys` (flanco ↑),
[`scene_cmd_cdc`](../rtl/video_source/scene_cmd_cdc.v) cruza los comandos de
escena (`SET_SPRITE`, `WRITE_HUD`, `COMMIT`) y de carga de memoria gráfica
(`WRITE_PAT`, `WRITE_BG`, `WRITE_FONT`, junto con `MEM_ADDR[9:0]` y
`MEM_DATA[23:0]`) hacia `CLK_BYTE` (flanco ↓) mediante un protocolo *toggle*
`REQ`/`ACK` que mantiene el bus estable hasta recibir el acuse, y devuelve
sincronizados `SYS_CMD_READY` y `SYS_COMMIT_PENDING` (este último solo se
activa para `COMMIT`). El core LiteX
[`VideoSceneMIPIDSIPHY`](../gateware/cores/video_scene.py) empaqueta este
puente junto con `video_source`, `mipi_tx`, `init_sequencer`, `panel_startup` y
`phy_core`, y expone los CSRs (`sprite_cfg`, `sprite_color`, `hud_cfg`,
`mem_addr`, `mem_data`, `cmd` y `status`) usados por el driver en C (`sw/gfx.h`,
`sw/gfx.c`). Consulta la [guía de la API gráfica](api_grafica.md) para la
integración del juego.

## MIPI_TX — control y datapath DSI

[`mipi_tx`](../rtl/mipi_tx/mipi_tx.v) conecta cuatro bloques sin estado propio.
El [diagrama interno](diagrams/mipi_tx/MIPI_TX.pdf) muestra ambos caminos hacia
`phy_if` y los retornos de control.

| Bloque | Responsabilidad e interfaz |
|---|---|
| [`LINK_FSM`](../rtl/mipi_tx/link_fsm/link_fsm.v) | En `LINE_WAIT`, con `READY && LOCK`, admite primero LP si hay `INIT_REQ`; en su defecto admite vídeo si hay `VID_REQ && VID_LINE_RDY`. Inicia `LP_TX` o `HS_PACKER`, selecciona la salida de `PHY_IF` y emite `CLK_REQ`/`HS_REQ`. Un contador reutilizado carga `N−1` en el primer ↓ de cada fase temporizada. `PK_DONE` da paso al drenaje y cierre; el reposo compensa la diferencia entre ráfagas cortas y activas. |
| [`FRAME_TIMING`](../rtl/mipi_tx/frame_timing/frame_timing.v) | Dentro de `LINK_FSM`. En el ↓ del inicio de `LP01`, `BURST_START` registra el `BURST_KIND` del índice vigente y hace avanzar el contador de línea. El descriptor se conserva durante la ráfaga. Véase el [datapath de encuadre](diagrams/mipi_tx/FRAME_TIMING.pdf). |
| [`LP_TX`](../rtl/mipi_tx/lp_tx/lp_tx.v) | `LP_START` inicia `ENTRY → CMD → DATA → EXIT`. El divisor genera un tick por símbolo; el contador de bit alterna marca y espacio y desplaza el byte LSB primero. El selector `0x87` se genera una vez por paquete; `INIT_NEXT` confirma solo cargas de la ROM. `LP_DONE` confirma el regreso a LP11, tras un tick de resguardo. |
| [`HS_PACKER`](../rtl/mipi_tx/hs_packer/hs_packer.v) | A partir de `PK_START` cuenta las palabras de la ráfaga seleccionada por `BURST_KIND`. En una línea activa consume el prefijo, la cabecera RGB, el payload, su CRC y EoTp. `VID_RD` solo está activo durante el payload RGB y habilita asimismo el CRC (semilla `0xFFFF`, polinomio reflejado `0x8408`, D0 antes de D1, sin XOR final). `PK_DONE` indica que la última palabra ya se registró en `PHY_IF`. |
| [`PHY_IF`](../rtl/mipi_tx/phy_if/phy_if.v) | Registra en ↓ los símbolos `LP_P`/`LP_N` de D0 y D1, y `HS_BYTE0`/`HS_BYTE1`. Selecciona reposo LP11, LPDT en D0, LP forzado en ambos carriles o HS. En HS inserta `0xB8` por carril al inicio; luego entrega `WORD[7:0]` a D0 y `WORD[15:8]` a D1. La habilitación de drivers pertenece al PHY. |

## PHY — relojes, serialización y pads

[`phy`](../rtl/phy/phy.v) conecta el datapath Gowin y devuelve `CLK_BYTE`,
`LOCK_RAW`, `LOCK`, `READY` e `ISO`. El
[diagrama del PHY](diagrams/phy/PHY.pdf) separa control y datos.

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
