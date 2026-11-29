# PPU_VIDEO_SOURCE — fuente de vídeo por línea

[Arquitectura vigente](arquitectura.md) · [Temporización DSI](temporizacion_dsi.md) ·
[Diagramas editables](diagrams/video_source/PPU_VIDEO_SOURCE.drawio) ·
[PDF](diagrams/video_source/PPU_VIDEO_SOURCE.pdf)

La fuente sustituye la instancia `video_source` en [`fpgbc.py`](../gateware/targets/fpgbc.py).
Recibe una línea de 360 píxeles RGB565 de un productor de prueba y entrega
dos payloads idénticos de 720 píxeles RGB888. El productor entrega las
líneas lógicas 0…359 en orden y vuelve a 0 para el siguiente cuadro. La fuente
no necesita conocer la coordenada Y: cuenta dos consumos completos por
línea y MIPI_TX sigue generando el encuadre y los paquetes DSI.
El [productor de prueba](../rtl/video_source/ppu_test_producer.v) usa R=X
módulo 32, G=Y módulo 64 y B=(X÷16) XOR (Y÷16), para hacer visibles
los cambios de píxel y de línea.

## TOP y contratos

| Puerto | Dir. | Bits | Contrato |
|---|---|---:|---|
| `CLK_BYTE` | E | 1 | Único dominio, 55 MHz nominales; fuente y productor transfieren en ↓. |
| `RST_BYTE` | E | 1 | Activo alto, síncrono en ↓ para el estado de la fuente y del productor; el reset compartido cubre también ↑ para el enlace. |
| `INIT_DONE` | E | 1 | Habilita vídeo; permanece alto desde fin de la ROM hasta reset. Se permite precargar antes. |
| `PIX_VALID` | E | 1 | El productor presenta un píxel; si no se acepta, conserva `PIX_VALID` y `PIX_RGB565` hasta la aceptación o reset. |
| `PIX_RGB565` | E | 16 | R[15:11], G[10:5], B[4:0]; un píxel por transferencia. |
| `PIX_READY` | S | 1 | El banco de escritura admite datos. Aceptación en ↓ con `PIX_VALID && PIX_READY`; las esperas no avanzan la dirección. |
| `VID_REQ` | S | 1 | Oferta por nivel, habilitada en `INIT_DONE` y al comienzo de un payload con la línea completa y el primer píxel precargado. |
| `VID_LINE_RDY` | S | 1 | Igual a `VID_REQ`. El enlace lee ambos en ↑ de `LINE_WAIT` si `READY && LOCK` y no hay `INIT_REQ` prioritario. |
| `VID_RD` | E | 1 | Habilita consumo en cada ↓ del payload RGB. No es acuse de admisión de ráfaga. |
| `VID_WORD` | S | 16 | Palabra actual, estable **antes** del ↓ con `VID_RD=1`; D0=`[7:0]`, D1=`[15:8]`. Se define cero si no hay píxel preparado o el vídeo está deshabilitado. |

No hay CDC. La oferta se mantiene hasta el primer ↓ con lectura; no se
retira por admisión ni durante una ráfaga corta. Una vez admitido un payload,
su banco queda reservado hasta servir las dos copias. El productor usa
exactamente 360 transferencias por línea, en orden X creciente y sin marcas
de comienzo o fin. Sólo el reset realinea un productor que pierda la cuenta.

### Contrato confirmado en RTL

- [`video_timing`](../rtl/video_source/video_timing.v) ofrece ambas señales
  con `INIT_DONE && !RST_BYTE && AT_START`.
  [`v_count`](../rtl/video_source/v_count.v) avanza en ↓ con lectura y
  vuelve al inicio al consumir la última palabra.
- [`link_fsm`](../rtl/mipi_tx/link_fsm/link_fsm.v) arbitra en ↑ para
  **todas** las ráfagas. La primera pasa por `CLK_PRE` (27 ciclos).
  [`frame_timing`](../rtl/mipi_tx/frame_timing/frame_timing.v) registra
  el descriptor del índice previo al avanzar el contador en ↓ de
  `BURST_START` (inicio de `LP01`). El descriptor es interno; la fuente no
  recibe ni ese pulso ni un acuse por línea.
- [`hs_packer`](../rtl/mipi_tx/hs_packer/hs_packer.v) y
  [`hs_packer_sel_dec`](../rtl/mipi_tx/hs_packer/hs_packer_sel_dec.v)
  activan `VID_RD` sólo para RGB con `CNT=2…1081`, inclusive. Si ↓0
  es `PK_START`, ↓0…38 son prefijo, ↓39…40 cabecera RGB, ↓41…1120
  payload, ↓1121 CRC y ↓1122…1123 EoTp.
  [`hs_packer_crc16`](../rtl/mipi_tx/hs_packer/hs_packer_crc16.v)
  toma D0 antes de D1; [`phy_if_hs_mux`](../rtl/mipi_tx/phy_if/phy_if_hs_mux.v)
  conecta el byte bajo a D0 y el alto a D1.
  [`reg_0`](../rtl/mipi_tx/reg_0.v) captura ambos en el mismo ↓ que el CRC;
  la fuente sólo cambia a la palabra siguiente **después** de ese ↓.

## Diseño bottom-up y flujo de control

1. **Conversión y empaquetado.** Para un píxel, expandir por réplica de
   bits: `R={r5,r5[4:2]}`, `G={g6,g6[5:4]}`, `B={b5,b5[4:2]}`.
   Dos copias horizontales de ese píxel generan los bytes `R G B R G B`.
   Un MUX combinacional por `RGB_PHASE` entrega `{G,R}`, `{R,B}`, `{B,G}`,
   en ese orden, compatible con [`color_bars`](../rtl/video_source/color_bars.v).
2. **Memoria y entrada.** Dos bancos de 360×16 en una RAM con un puerto
   de escritura y otro de lectura, síncronos en ↑ del mismo `CLK_BYTE`.
   Las interfaces externas y el control conservan ↓. Se usa ↑ en la
   BSRAM para evitar un reloj invertido en lógica. Dirección por
   píxel `{BANK, IDX[8:0]}`: 0…359 y 512…871; el orden RGB565 es el del
   bus, sin direccionamiento por byte ni relleno entre píxeles de un banco.
   `ACCEPT = PIX_VALID && PIX_READY` captura dirección y dato en ↓;
   la BSRAM los escribe en el ↑ siguiente. Al aceptar el índice 359
   se marca `FULL[WR_BANK]`, se alterna `WR_BANK` y vuelve `WR_IDX=0`.
   `PIX_READY = !RST_BYTE && !FULL[WR_BANK]`.
3. **Lectura y repetición.** `RD_BANK` selecciona la línea más antigua.
   Si `FULL[RD_BANK] && !HEAD_VALID`, la RAM lee el índice 0 en ↑ y el
   siguiente ↓ publica `P_CUR[15:0]` y `HEAD_VALID`.
   `WORD_VALID = !RST_BYTE && INIT_DONE && HEAD_VALID` habilita el MUX
   de salida; `ADV = WORD_VALID && VID_RD` incrementa `RGB_PHASE` en ↓.
   Para fase 2 en un índice <359, el ↑ anterior al consumo lee
   `PIX_IDX+1` desde la RAM. El ↓ consume `{B,G}` del píxel previo,
   carga `P_CUR` con la salida de RAM, vuelve a fase 0 y sube `PIX_IDX`.
   El packer deriva `VID_RD` de estado registrado en ↓, así que la
   habilitación de lectura ya se conoce antes del ↑ intermedio.
   Sin `RAM_RD_EN`, `P_CUR` conserva el píxel.
4. **Fin de línea física.** Con `ADV && PIX_IDX==359 && RGB_PHASE==2`,
   volver a índice y fase 0. Si `SECOND_COPY=0`, ponerla a 1 y cargar
   P0, releído en el ↑ anterior a ese ↓, conservando el banco lleno y válido. Si
   `SECOND_COPY=1`, limpiar `FULL[RD_BANK]` y `HEAD_VALID`, alternar
   `RD_BANK` y limpiar `SECOND_COPY`. Se puede escribir el banco liberado
   desde el siguiente ↓, a la vez que se precarga el otro si ya está lleno.

No hace falta una FSM adicional: `FULL[1:0]` representa propiedad de los
bancos, `HEAD_VALID` validez de la salida registrada, `SECOND_COPY` la
repetición vertical y los dos contadores de 9 bits y la fase de 2 bits
representan posición. El controlador combinacional habilita escritura,
precarga, avance y liberación con esas condiciones. La oferta común es
`WORD_VALID && PIX_IDX==0 && RGB_PHASE==0`.
La aceptación requiere un banco libre y la lectura uno lleno. La única
coincidencia física en un mismo banco es el ↑ en que se escribe el último
píxel (359) y se precarga el primero (0); las direcciones son distintas.
Los eventos simultáneos de llenar y liberar afectan bits distintos de
`FULL`; ambos se conservan.

El reset tiene prioridad: `FULL`, `HEAD_VALID`, selectores de banco,
índices, fase y `SECOND_COPY` vuelven a cero; se anulan las ofertas,
`PIX_READY`, `ADV` y los enables de RAM; se descarta una escritura
pendiente. No se reinicia la matriz ni `P_CUR`; se ocultan los datos
hasta tener una nueva línea completa. El productor reinicia
su secuencia y el enlace reinicia el encuadre al mismo tiempo.

## Presupuesto y comportamiento ante demora

| Magnitud | Presupuesto nominal |
|---|---:|
| Ciclo `CLK_BYTE` | 18,182 ns |
| Llenado por línea, sin esperas | 360 transferencias, 6,55 µs; la precarga de P0 usa el ↓ siguiente |
| Payload por línea física | 360 × 3 = 1080 palabras contiguas, 19,64 µs, 110 MB/s |
| Cadencia de líneas físicas | 1166 ciclos, 21,20 µs; dos activas por línea lógica, 2332 ciclos |
| Caudal medio de entrada durante activas | 360/2332 ≈ 0,154 píxeles/ciclo; 8,49 Mpíx/s |
| Datos útiles en RAM | 2 × 360 × 16 = 11 520 bits (1440 bytes) |
| Espacio direccionable | 1024 × 16 = 16 384 bits |
| Estado fuera de BSRAM | 26 bits de control/posición, 27 de escritura pendiente y 16 de `P_CUR` |

El payload consume una palabra en cada ↓. Para cada `i=0…359`, los
flancos `3i`, `3i+1`, `3i+2` relativos al primer consumo ven el mismo
`P_CUR`; el último publica `i+1` si existe, leído en el ↑ intermedio.
Cada vuelta lee 360 píxeles
y emite 720 sin almacenar RGB888 ni copias. El camino RAM/selector a
`PHY_IF` y CRC dispone de un periodo desde `P_CUR`; los caminos entre
BSRAM y registros en ↓, y de oferta a `LINK_FSM`, disponen de medio
periodo nominal (≈9,09 ns).

**Plazo de entrega.** En una secuencia activa sin esperas y con `READY &&
LOCK`, numerando ↓0 al comienzo de `LP01`, `PK_START` cae en ↓15 y los
consumos en ↓56…1135. La siguiente admisión es el ↑ anterior al ↓1166.
Para llegar a ella, la línea debe terminar de escribirse como máximo en
↓1164 y precargar P0 en ↓1165. Con un solo banco liberado en ↓1135,
sólo quedarían 29 flancos de escritura (↓1136…1164), frente a 360
necesarios. Con dos bancos, el banco liberado tras la segunda copia de
la línea lógica `n` puede recibir `n+2` mientras el otro sirve `n+1`.
Para activas contiguas, respecto a ese ↓ de liberación, puede escribir
en ↓1…2361 (360 aceptaciones; hasta 2001 flancos sin aceptar),
precargar en ↓2362 y llegar a la admisión anterior a ↓2363.
Este margen es para el productor cuando un banco está disponible; al
arranque, completar y precargar la primera línea precede a la primera
admisión. Al cruzar cuadro, la línea 0 siguiente debe estar pronta para
la **primera corta** si se quiere mantener la cadencia.

**Demora.** Sin línea completa y precargada se bajan juntas las ofertas.
`LINK_FSM` espera en `LINE_WAIT`; `FRAME_TIMING` no avanza hasta iniciar
la próxima ráfaga. Se alarga el intervalo entre ráfagas y se retoma el
orden original al llegar los datos. Una ráfaga admitida sigue hasta EoTp
sin pausas de la fuente; no se descarta, rellena ni repite una línea vieja.
El mismo bloqueo puede retrasar también VSS y HSS/HSE de blanking. Las
23 ráfagas cortas entre dos zonas activas (15 finales y 8 iniciales)
no consumen datos ni alteran el banco o la copia; tras ofrecer la línea
0 siguiente para la primera corta, ese mismo dato queda listo durante
todas ellas. El blanking de 68 bytes **dentro** de una activa también
lo genera el packer, sin lectura. La interfaz vigente no permite que
la fuente distinga en el arbitraje una corta de una activa. La cadencia
de 1166 ciclos es nominal; la tolerancia del panel a intervalos extendidos
queda por revisar.

## Casos de verificación para la implementación

| Caso | Comprobación |
|---|---|
| Conversión | Negro y blanco; primarios; `0x8C51` → RGB `8C 8A 8C`; comprobar también `0x8C47` → `8C 8A 39`, palabras `8A8C`, `8C39`, `398A`, en el PHY y con el CRC en orden D0/D1. |
| Escalado XY | Patrón con X e Y distintos; comparar el RGB recibido en `(x,y)` con el productor en `(⌊x/2⌋,⌊y/2⌋)` de la zona activa. Comparar los 1080 consumos contiguos de cada copia. |
| Límites | P0 rojo (`F800`) y P359 azul (`001F`): primera palabra `00FF`, última `FF00`; comprobar precarga antes de la primera lectura y captura del dato previo a ↓. |
| Cambio de copia/banco | Último ↓ de la primera copia relanza P0 y no libera; último ↓ de la segunda libera. Probar llenado y liberación simultáneos en bancos distintos, escritura en el banco liberado y alternancia FIFO. |
| Productor tardío | Insertar huecos por `PIX_VALID` y retención por `!PIX_READY`; probar último píxel justo en el plazo y un ciclo después. Verificar espera antes de activa y antes de corta, cuadro sin saltos al reanudar y ausencia de burbujas dentro del payload. |
| Blanking | Contar 8 cortas iniciales y 15 finales; `VID_RD=0`, sin rotar el banco ni incrementar fase/copia. Comprobar que una línea ya ofrecida queda intacta hasta la activa. |
| Reset | Aplicar al llenar, con oferta pendiente, durante ambas copias y durante blanking. Verificar máscaras, descarte de ambos bancos, reinicio del productor y P0 de la línea 0 como primer dato activo tras reinicialización. |

El [banco dirigido](../sim/integration/ppu_video_source/ppu_video_source_TB.v)
ejercita el transmisor sin el modelo de pads para inyectar demoras y resets.
El [banco de placa](../sim/integration/mipi_tx/mipi_tx_TB.v) comprueba RGB,
CRC y encuadre desde los pads modelados. La tolerancia del panel a la
política de demora requiere validación en placa.

En la GW2AR-LV18, `make build` mapeó la RAM a una BSRAM en `CLK_BYTE`
y nextpnr reportó 77,01 MHz para ese reloj (objetivo: 55 MHz).
El informe detallado no incluye el camino BSRAM → `P_CUR`; ese margen
de medio ciclo queda sin comprobar en la herramienta utilizada.
La auditoría omite los ceros de inicialización que genera Yosys sólo
para ese búfer, cuyo contenido inicial es irrelevante; verifica la
relectura del mapa de configuración del bitstream resultante.
