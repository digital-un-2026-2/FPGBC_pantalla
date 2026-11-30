# Diseño — scanout RGB565 desde la PSRAM SiP

[Draw.io editable](diagrams/system/FPGBC_PSRAM_SCANOUT.drawio) ·
[PDF](diagrams/system/FPGBC_PSRAM_SCANOUT.pdf) ·
[Lector](ppu_framebuffer_reader.md) · [Fuente](ppu_video_source.md)

Este documento registra el diseño y la evidencia del PR #28.
El [scanout segmentado](ppu_psram_burst_segmentation.md) actualiza el perfil
offline y su verificación.

**Diseño aprobado; diagnóstico implementado.** Target `fpgbc_psram_scanout`, independiente de
`fpgbc`. El [target de referencia](../gateware/targets/fpgbc.py) conserva el
productor de prueba; se reproduce con `pixi run make BUILD=build/ppu-test-producer build`
y, con la placa conectada, el mismo `BUILD` y `configure-gowin`. El target
nuevo cargará un solo cuadro fijo por hardware al arrancar. Usará un enlace
Wishbone privado, con dos propietarios excluyentes por fase. La ruta de vídeo
será PSRAM → `GowinHyperRAM` → `ppu_framebuffer_reader` → `ppu_video_source` →
`mipi_tx`. No requiere firmware, CPU, mapa del SoC ni árbitro general.

## 1. Referencias y límite que condiciona la aprobación

| Referencia | Uso en este diseño |
|---|---|
| `FPGBC_pantalla@67a23b510f0ff43a6403b1eea59206fb0b8b695b` (PR #27) | Contratos del lector, fuente y enlace. Diagramas vigentes: `PPU_FRAMEBUFFER_READER`, `PPU_VIDEO_SOURCE`, `FPGBC_TOP` (cableado general), `MIPI_TX`, `CLOCK_GEN`, `CLOCK_DDR`, `HS_SERIALIZER`, `DPHY_PADS`, `PHY_SUPERVISOR` y `PANEL_STARTUP`. Para instancias y nombres actuales prevalece el target de esa revisión. |
| [FPGBC_digital_UN/main `20d2269b6adb431608419522d1efaee63a79a0cd`](https://github.com/digital-un-2026-2/FPGBC_digital_UN/tree/20d2269b6adb431608419522d1efaee63a79a0cd) | `soc/FPGBC_unal_{target,platform}.py`, `pixi.lock`, `scripts/build_nextpnr.sh`, `scripts/apycula_psram/` y wheel SiP. El repositorio reporta canal 0 probado en placa; no reporta servicio por línea DSI. |
| [LiteX `5ac59f5ee3775a136401e34cc4d1ec55f4fb3e09`](https://github.com/enjoy-digital/litex/tree/5ac59f5ee3775a136401e34cc4d1ec55f4fb3e09) y Migen `e19524c963a8342952840983047557707fbe0b6a` | Versiones fijadas por esa referencia. Se examinó `gowin_hyperram.py`, `hyperbus.py`, `gowin_gw1n.py`, `stream.py`, `wishbone.py` y los punteros/sincronizadores de `AsyncFIFO`. El lock de pantalla usa otro LiteX (`8e0e71c`); fijar el de la referencia en el flujo de integración. |
| [Gowin DS226-2.7E](https://cdn.gowinsemi.com.cn/DS226E.pdf), tabla 1-2, §2.2.3; [IPUG525-1.3.1E](https://cdn.gowinsemi.com.cn/IPUG525E.pdf), §§3, 6–8 | SiP x16 agregado, 64 Mbit, 1,8 V. El IP Gowin documenta longitudes configurables 16/32/64/128 y usa W955D8MBYA como ejemplo. Son datos del IP/ejemplo, no una identificación del dado de esta placa ni una especificación de ráfaga lineal ilimitada. |
| [Winbond W955K8MBYA A01-002](https://mm.digikey.com/Volume0/opasdata/d220001/medias/docus/5025/W955K8MBYA_RevA01-002_9-16-22.pdf), §§9.5.2, 11.3, 12.3 | Parte x8 de 32 Mbit relacionada: `tCSM=4 µs` en su rango especificado; `tRP≥200 ns`, `tVCS≤150 µs`. Referencias de diagnóstico, no límites certificados del SiP. |

**Primera limitación, por cálculo y código.** En el PHY fijado, `clk_ratio="2:1"`
ejecuta el PHY a 80 MHz; `HyperRAMClkGen` usa cuatro fases, de modo que el CK
en CS# activo es de **20 MHz** y x8 DDR entrega como máximo **40 MB/s**.
Una sola selección para 720 bytes requiere **al menos 18 µs** de datos
(`720/40 MB/s`), más CA, latencia, posibles cruces de fila y cola. Con un
`tCSM` de 4 µs la propuesta es incompatible aun con una línea perfectamente
visible; no hay corte por duración de CS# en esa revisión. En el extremo
opuesto, 180 selecciones aisladas con los 9 ciclos `END` entre ellas cuestan
al menos `179×9×25 ns = 40,275 µs` sólo en `END`, frente a 35,725 µs de
presupuesto total. El código sí puede continuar lecturas adyacentes, pero
eso no certifica legalidad física ni tiempo máximo.

**Puerta de decisión.** Antes de habilitar scanout sostenido, obtener el
límite de CS# bajo, intervalo CS# alto y límites de arranque/latencia para
el SiP real (documentación del dado/Gowin y diagnóstico de ID/CR; el ID
por sí solo no fija todos los límites). Medir primero comandos cortos y
registrar la primera divergencia: configuración del dispositivo, duración
de CS#, separación, datos o presupuesto. Una guarda de diagnóstico en
`sys2x` cortará y enclavará fallo antes de exceder el límite autorizado,
con margen para detección/ruta; fijar su umbral tras el análisis eléctrico
y temporal. Si el límite real no está disponible, no declarar conforme
ni habilitar el ensayo sostenido de 180 palabras bajo una selección.

Alternativas **para revisión si falla la puerta**, sin seleccionarlas:

1. Conservar 180 beats en el puerto del lector y cortar en el controlador
   por máximo de bytes/CS# y frontera física si aplica, reanudando desde la
   siguiente dirección sin ACK ficticio. Por ejemplo, 16 palabras de 4 B
   (**64 B** por comando) implican 12
   comandos por línea contando el resto. A 20 MHz el payload total sigue
   tomando 720 ciclos `sys`; los 709 ciclos restantes para 1429 son
   ≈59 ciclos/1,48 µs de overhead medio por comando. Es un objetivo
   calculado, sujeto a simulación del controlador y medición, no una garantía.
   Cambiar sólo `CTI` no fuerza el corte en esta revisión.
2. Evaluar un PHY más rápido o un IP Gowin con ráfagas acotadas si la
   segmentación no cumple. Recalcular PLL, captura RWDS, restricciones de
   pines, recuperación, empaquetado y `W`. Mantener el búfer y el encuadre
   mientras sus contratos alcancen. Presentar trazas y presupuesto antes
   de cambiar el controlador o la arquitectura.

## 2. Datapath, mapa y carga

Se usa `chip=0, data_width=8, clk_ratio="2:1", sys_clk_freq=40e6`,
`bus_standard="wishbone", with_bursting=True, latency=7`,
`latency_mode="fixed", cs_high_cycles=9, with_csr=False`. Son parámetros
del controlador, no la configuración confirmada del dado. La habilitación
de tráfico exige verificar primero su compatibilidad; el puerto privado de
registros (16 bits) puede leerse en diagnóstico, con el puerto de datos
inactivo y el mismo aislamiento/fence. No hay escritura de CR sin una
configuración justificada por el SiP.

| Concepto | Dirección o tamaño |
|---|---|
| Canal físico 0 | `0x000000…0x3FFFFF` como offsets de byte del canal de 4 MiB de la referencia. |
| Reserva exclusiva, `[inicio, fin)` | **`[0x003C0000, 0x003FF480)`**, 259 200 bytes (`0x3F480`), 64 800 palabras. Último byte `0x003FF47F`. |
| `FB_BASE`, en bytes para el lector | `0x003C0000`; se conecta `ADR` directo, sin remapeo, truncamiento ni `strip_origin`. El `0x403C0000` del banco anterior corresponde a su mapa SoC; aquí no existe ventana `0x40000000`. |
| Dirección de palabra | `0x000F0000 + 180*y + j`, `0≤y≤359`, `0≤j≤179`; última `0x000FFD1F`. Wishbone `ADR[29:0]`; el CA lo convierte a dirección nativa de medias palabras para x8. |
| Píxel `(x,y)` | Offset **lógico** `FB_BASE+720*y+2*x`, sin relleno; `[15:0]=P(2j,y)`, `[31:16]=P(2j+1,y)`. Ej. `F800,001F` → palabra `001FF800`, bytes de menor a mayor dirección lógica `00 F8 1F 00`. El core fijado usa `reverse=True` al convertir TX/RX: emite primero `[31:24]` en DQ (`00 1F F8 00` para ese ejemplo) y reconstruye la misma palabra al leer. El orden DQ se verifica en el modelo de pads; no permutar mitades en Wishbone para compensarlo. |

Un comparador de rango en el puerto privado valida cada dirección WB.
Sólo el cargador escribe; el resto del canal queda inaccesible a Wishbone.
`DAT-READ-DRAIN`, los FIFOs y la cola de reloj pueden producir **lecturas
físicas especulativas** después del último dato pedido. La cola
`[0x003FF480, 0x00400000)` (2944 B) queda sin asignar, sin escrituras y
sin datos útiles; el banco con pads debe acotar la lectura especulativa
por debajo de fin de canal y demostrar que queda descartada, también en
límites de línea. La reserva útil sigue siendo exactamente 259 200 bytes.

**Patrón reproducible sin transferencia externa.** Un contador de pares
`j[7:0]`, otro de filas `y[8:0]` y un `ADR[19:0]` con incremento por
terminación reemplazan multiplicadores y ROM de cuadro. Generar
`pack(r,g,b)=(r<<11)|(g<<5)|b`, `l=y&63`, `h=y>>6`. Para el interior
(`j=1…178`):

- Par: `pack((j&31) XOR h, l, 4+(j>>4))`.
- Impar: `pack(31-((j&31) XOR h), l XOR 63, 27-(j>>4))`.

En `x=0,1,358,359`, respectivamente:
`pack(31,l,h)`, `pack(h,l,31)`, `pack(0,l,16+h)`, `pack(16+h,l,0)`.
La fase par/impar, la fila completa (incluidos sus bits altos) y los
cuatro bordes quedan codificados. En DSI cada píxel se repite dos veces
en X/Y, expandido a RGB888 según el contrato de la fuente. Un modelo
independiente reconstruirá el cuadro y sus bordes.

**Control de arranque/rearme (`↑sys`).** Estados Moore; avances por ACK
válido y comparaciones de fin. `FB_VALID=0` desde POR en cualquier fallo
o rearme. Secuencia:

1. `ARRANQUE`: aísla bus, reinicia controlador/dispositivo y espera
   `MEM_READY` (§4). Selecciona sólo la ruta de diagnóstico/carga. Si se
   autoriza el diagnóstico corto pero queda pendiente el permiso de
   scanout de §1, finalizar la verificación sin publicar `FB_VALID`.
2. `ESCRIBE`: 64 800 escrituras clásicas, `WE=1`, `SEL=1111`,
   `CTI=000`, `BTE=00`. `CYC/STB` bajan tras cada ACK; mantener
   `ADR/DAT_W/SEL` mientras espera. Cada ACK acredita aceptación
   interna; **puede preceder** a la salida de bytes en DQ. En `CIERRA`,
   esperar el cierre físico tras cada palabra (también la última)
   antes de lanzar el siguiente ciclo.
3. `VERIFICA`: reinicia contadores a base y relee la reserva completa
   con transacciones clásicas de una palabra, cierre/drenaje entre
   ciclos. Compara la palabra íntegra con el patrón. El fence
   `MEM_IDLE` comprueba core en `IDLE` tras `END`, PHY en `IDLE`,
   CS# alto, camino TX vacío y fin de RX consumido, con FIFO/convertidor
   de RX sin dato pendiente. Las indicaciones de `sys2x` se certifican
   mediante nivel estable/confirmación sincronizada hacia `sys`; se
   comprueba la ruta real del marcador `last`. La separación entre
   pruebas cortas se fija al menos en el CS# alto requerido.
4. `LISTO`: tras **64 800 escrituras cerradas y 64 800 lecturas correctas**
   y el último `MEM_IDLE`, deja un intervalo con el bus inactivo,
   publica `FB_VALID` y concede el puerto al lector hasta el próximo
   reset. La liberación local en `sys` y `CLK_BYTE` es sincronizada.
   La ROM no sustituye esta confirmación: `INIT_DONE` del secuenciador
   habilita DSI una vez inicializado, y la fuente exige línea 0
   completa/precargada antes de ofrecer el primer vídeo/VSS.
5. `FALLO`: enclava causa y época, cierra permisos y aísla. Un rearme
   explícito vuelve a `ARRANQUE`; siempre recarga todas las palabras,
   incluso si la PSRAM retuvo datos. En `LISTO` no se puede escribir.

`RST_BYTE` de la nueva época se comparte con fuente, TX, secuenciador,
prearranque y PHY de placa; mantenerlo durante la carga deja panel y
backlight en su política de reset. La PLL DSI y el supervisor de reloj
pueden cualificarse mientras el vídeo está retenido.

## 3. Puerto Wishbone del lector

| Señales (relativas al lector) | Contrato en `↑sys` |
|---|---|
| Salidas `WB_CYC`, `WB_STB`, `WB_WE` (1 bit c/u) | `CYC=STB=1` desde el lanzamiento hasta el ACK 179, excepto error/reset; `WE=0`. Sin `STALL`: conservar solicitud y control hasta terminación. |
| Salidas `WB_ADR[29:0]`, `WB_SEL[3:0]`, `WB_DAT_W[31:0]` | Una palabra pendiente, 4 byte lanes activas, `DAT_W=0`. Sólo avanzar dirección tras ACK bueno. |
| Salidas `WB_CTI[2:0]`, `WB_BTE[1:0]` | `010` para 0…178, `111` para 179, `BTE=00` siempre. El frontend toma `CTI==010` como sugerencia y no consume `BTE`; el CA manda acceso lineal. La continuación exige lectura adyacente y petición nativa válida en el momento adecuado. |
| Entradas `WB_ACK`, `WB_ERR` (1 bit), `WB_DAT_R[31:0]` | Termina con `CYC && STB && (ERR || ACK)`, con prioridad `ERR`. Escribe/publica sólo con ACK válido de su época. No usar palabras drenadas, respuesta espontánea ni código de datos para señalar error. |

El ACK nativo de lectura pasa por `HyperRAMWishboneFrontend`. El primer
ACK puede ocurrir con `pending_read=1`; sólo después el maestro presenta
`ADR+1`. `DAT-READ-DRAIN` da la oportunidad de aceptar/contestar esa palabra;
la continuación puede aceptar y responder en el mismo ↑. El final lógico
`111` **no** ordena parar CS# por sí solo: la condición de lectura del
core Wishbone permite continuar aun con otro `CTI`. Al final, retirar
`CYC/STB` y comprobar cierre y cola antes de conceder otra fase. Medir
CS# desde el PHY, no inferirlo de `CYC`.

El core no genera `ERR` útil de memoria. El puerto directo evita la clase
`wishbone.Timeout` y su ACK sintético `FFFFFFFF` (con `timeout.error`
separado). Si alguna variante pasara por esa clase, debe usar ese indicador
en el mismo flanco y entregar `ERR=1, ACK=0`; `0xFFFFFFFF` con ACK genuino
es un dato válido. En esta propuesta, violación de dirección/propietario o
watchdog local producen fallo explícito sin ACK. Separar umbral de plazo
(`W>1429`, registra incumplimiento) de aborto de transacción (p. ej.,
2048 ciclos `sys` desde `CYC` para lectura de línea sin concluir, además
de la guarda CS# que tiene prioridad). Ni ese watchdog ni un error
fabrican un dato; el monitor conserva la causa antes del corte.

## 4. Pines, relojes y reset de transacciones

### SiP y convivencia eléctrica

`GW2AR-LV18EQ144PC8/I7`, nextpnr: `family=GW2A-18C`,
variante `GW2AR-18C`, paquete `eLQFP144P`. Nombres de puerto
exactos; `R/C` es coordenada **1-based** del JSON de referencia, y
`A/B` su BEL. Los IOB SiP no son números de los pines externos del QFP.

| Puerto | Canal 0 activo, banco 2 (R/C/BEL) | Canal 1 no usado, banco 7 (R/C/BEL) |
|---|---|---|
| `O_psram_ck`, `O_psram_ck_n` | `[0]`: `8/56/A`, `8/56/B` | `[1]`: `11/1/B`, `11/1/A` |
| `O_psram_cs_n`, `O_psram_reset_n` | `[0]`: `9/56/A`, `12/56/B` | `[1]`: `9/1/B`, `3/1/A` |
| `IO_psram_rwds` | `[0]`: `3/56/A` | `[1]`: `15/1/B` |
| `IO_psram_dq` | `[0]`→`[7]`: `12/56/A`, `11/56/B`, `11/56/A`, `9/56/B`, `5/56/B`, `5/56/A`, `4/56/B`, `3/56/B` | `[8]`→`[15]`: `3/1/B`, `8/1/A`, `8/1/B`, `9/1/A`, `12/1/A`, `12/1/B`, `13/1/B`, `15/1/A` |

**Convención:** el JSON guarda `row,col` **0-based**; la tabla de arriba
muestra filas y columnas 1-based para ubicarlas como IOR/IOL
(por ejemplo JSON `7,55,A` = IOR8A = `8/56/A` en la tabla).
Restringir por chipdb `sip_cst`, sin `IO_LOC` externo. Si se mantienen los
puertos del canal 1 por el wrapper, dejar CS# alto, CK/CK# quietos,
RESET# bajo y DQ/RWDS en Z. PSRAM BANK2/7 es 1,8 V según DS226; verificar
el estándar efectivo y VCCIO de BANK2 en el empaquetado, pues las entradas
del JSON tienen `iostd=null`. No heredar el estándar de un banco DSI.

DSI conserva BANK0 LP `LVCMOS12` (P/N D0 `122/123`, D1 `124/125`,
CLK `126/128`, resistencias de 100 Ω) y BANK1 HS `LVDS25` (D0 `117/116`,
D1 `115/114`, CLK `113/112`). Conservar aislamiento/guardas, `IODELAY`
de 32 taps, referencia pin 11, pulsador activo bajo pin 120,
`PANEL_CTRL` pin 26 y backlight pines 46/47.

### Relojes y restricciones de integración

| Reloj | Generación y uso | Restricción nominal |
|---|---|---|
| `CLK_REF` | Oscilador 40 MHz, pin 11 → IBUF, base común a rPLL DSI y rPLL PSRAM | 25 ns |
| `CLK_HS`, `CLK_BYTE` | rPLL DSI existente: `IDIV_SEL=1,FBDIV_SEL=10,ODIV_SEL=4` (VCO 880 MHz), `CLKOUT=220 MHz`, `CLKOUTD=/4=55 MHz`; conservar ruta dedicada y BEL vigente `X55Y45/PLL` como referencia de enrutado | 4,545 / 18,182 ns |
| `PCLK_110` | `CLKDIV` dedicado de DSI desde 220 MHz para OSER4; D0/D1 OSER8 mantienen 55/220 MHz | 9,091 ns |
| `CLK_SYS2X`, `CLK_SYS` | Segunda rPLL (otro BEL legal, a verificar en P&R): `IDIV_SEL=0,FBDIV_SEL=1,ODIV_SEL=8` (VCO 640 MHz), `CLKOUT=80 MHz`, `CLKOUTD=/2=40 MHz`, sin fase extra. PHY PSRAM y muestreo DQ/RWDS en ↑80 MHz; frontend/loader/lector en ↑40 MHz. | 12,5 / 25 ns |
| `CK/CK#` SiP | Salida de interfaz, 20 MHz por contador de cuatro fases y etapas del PHY, válida con CS# bajo; no se distribuye como reloj fabric del TOP. | 50 ns nominal; comprobar fase, duty, ventanas DQ/RWDS y setup/hold de CA |
| `CLK_WD` | OSC independiente existente / BUFG, ~31 MHz. Supervisa actividad ref/byte y añadir pruebas de actividad sys/sys2x para aislar aunque pare un reloj. | 32,258 ns nominal |

Extender las restricciones de [`fpgbc.sdc`](../constraints/fpgbc.sdc)
para el target nuevo; declarar relaciones generadas, verificar uso de
spines/recursos dedicados en las dos PLL y DSI. Si la herramienta sólo
admite `create_clock` con periodos independientes, complementar con
auditoría de fase/relación y paths de medio ciclo; no tratar reportes de
Fmax como prueba del cruce. En DSI revisar `↑→↓` y `↓→↑` de ≈9,09 ns,
incluidos BSRAM→píxel, BSRAM→`P_CUR` y oferta→arbitraje. En PSRAM
acotar tiempos entre pad, etapas a 80 MHz y ventana de RWDS/DQ (modelo de
IO, bitstream y validación eléctrica si STA no los modela). `sys/byte`
se tratan como CDC: tokens de dos FF del lector y RAM 1W/1R 180×32;
`sys/sys2x` usan FIFO asíncronas LiteX aunque las salidas estén
relacionadas. Limitar skew de punteros Gray y enrutar los sincronizadores
con colocación local; excepciones sólo hacia primeras etapas de CDC
intencionados, nunca sobre caminos RAM/serializador síncronos.

### Reset sin ACK de otra época

1. **Aserción.** POR, pulsador, pérdida de lock/actividad, prueba de
   reset pendiente o fallo enclavado producen un corte común.
   Inmediatamente, enmascarar `CYC/STB` y `ACK/ERR` entre épocas,
   quitar `FB_VALID` y dueño del bus, deshabilitar salida DQ/RWDS,
   elevar CS# y bajar RESET# de canal 0. La frontera de pads debe poder
   forzar esos niveles incluso sin `sys2x`; no se supone que los
   `MultiReg` de `GowinHyperRAM` aíslen instantáneamente. CK se deja
   volver a reposo por el PHY mientras CS# está alto; no se inserta
   otro generador de reloj. DSI queda cortado por `RST_BYTE`/`ISO`.
2. **Invalidación efectiva.** Con ambas salidas de PLL estables, aplicar
   reset activo alto real en `sys` y `sys2x`: frontend
   (`pending_read/write`), FSM del core, convertidores, PHY,
   TX/RX, FIFO síncronas y **ambos lados** de las dos FIFO asíncronas.
   Mantener las interfaces `valid/ready` cerradas mientras los relojes
   vuelven y cada dominio observa el reset, incluido el vaciado de los
   sincronizadores `reset_less` de puntero/IO. Los arrays no se borran.
   Usar una confirmación de al menos ocho flancos activos en cada
   dominio con reset aplicado y punteros de origen a cero; validar
   esta cota contra la netlist de la versión fijada. Resetear sólo
   `core.rst` actúa sobre el dado; bajar sólo `CYC` tampoco cancela
   el `pending_read`.
3. **Cuarentena.** Soltar resets locales sincronizados en sus ↑
   con ambas rutas WB aún cerradas. Observar ambos caminos vacíos,
   FSM en `IDLE`, CS# alto, DQ/RWDS en Z y CK en reposo antes de
   quitar aislamiento de los datos. Soltar RESET# tras pulso mínimo y
   esperar recuperación/power-up antes de `MEM_READY`; propuesta
   conservadora inicial de 1 µs de pulso (40 ciclos sys) y 200 µs
   de espera (8000), a confirmar con el SiP. Mantener bus sin
   `CYC/STB`, registrar cualquier `ACK` residual de la cuarentena
   y prohibir rearme mientras no haya confirmación de vacío/idle.
4. **Nueva época.** Primero diagnóstico/carga; sólo tras publicar
   `FB_VALID` se libera el coordinador del lector, usando su reset
   común `ppu_framebuffer_reset` para tokens, fuente y enlace.
   `RST_BYTE` debe cubrir ↑ y ↓. El reset efectivo para vídeo incluye
   la petición del supervisor DSI y `!FB_VALID`, pero la retención de
   vídeo no se realimenta como fallo del supervisor ni impide arrancar
   el controlador. El lector lanza base desde `WAIT_BUFFER`, con
   contadores/tokens a cero. Sólo un nuevo `req_valid && req_ready` de
   esa época puede originar el ACK 0. Justificación: se eliminan tanto
   aceptación pendiente como bytes/flags en tránsito y se cancela la
   transferencia en el dado, antes de volver a aceptar solicitudes.

## 5. Medición y criterios

**Medición `sys`.** Contador libre y resta modular desde el ↑ que activa
`CYC` del lector (cargar timestamp en el evento de lanzamiento, no en el
↑ siguiente si se detecta `CYC` ya alto) hasta el ↑ del ACK cualificado
número 180 inclusive como evento final: `W = t(ACK[179]) − t(lanzamiento)`.
Incluye espera inicial y huecos; no incluye descarga de píxeles.
Contar 180 ACK, guardar máximo, fila, cuadro, primera violación,
histograma opcional fuera del FPGA a partir de capturas, y registrar
abortos aparte. Presupuesto repetible: **1429 ciclos a 40 MHz =
35,725 µs**; `(1429+3)×25 ns + 363×(1/55 MHz) = 42,400 µs = 2332 Tbyte`.
El plazo de aceptación tras banco libre (↓2361) no sustituye el periodo
sostenido. No descartar muestras activas lentas porque ya hubiera una
línea precargada.

**Medición `CLK_BYTE`.** En ↓ capturar `link_fsm.BURST_START` (inicio LP01)
y el `NEXT_PERIOD[9:0]` previo a su incremento. Restar timestamps de
comienzos consecutivos. Verificar **1166 ciclos** en régimen por cada
intervalo, incluidos `727→728` (última activa → primera corta),
`742→0` y `7→8`; registrar máximo, índice y primera excepción. Separar
arranque/reset: no comparar un intervalo sin dos ráfagas de la misma
época y medir aparte inicio/`CLK_PRE` de 27 ciclos. Contar 1080 `VID_RD`
contiguos por activa y cero por corta, 720 activas + 23 cortas por
cuadro. Capturar también `VID_REQ/VID_LINE_RDY`, `READY/LOCK`, P359
aceptado y cierre de copia para localizar una demora antes de una corta.

**Lectura de instrumentos.** Contadores en sus dominios sin
retroalimentación al camino de vídeo. Registrar en `sys2x` duración máxima
CS# bajo, mínima separación CS# alto entre selecciones y número de
selecciones por línea (snapshot con orden de eventos/ID de línea y
handshake; comprobar desfase del cierre tras ACK 179). Para placa se
propone UART de diagnóstico sin CPU por GB Link a 115200 8N1
(`TX=27`, `RX=28`, LVCMOS33 de la referencia, adaptador separado de JTAG
y GND común); comprobar el sentido/continuidad del adaptador de placa.
Comando `s`: snapshot con solicitud/acuse a los dominios y buses
mantenidos estables hasta recogerlos, sin sincronizar bits por separado.
Comando `r`: armar una sola inyección de reset en el siguiente acceso al
**primer beat de la línea 1**, cuando exista aceptación nativa
sin respuesta y antes del ACK. Su dato difiere del de la línea 0, y los
beats encadenados pueden aceptar y responder en el mismo flanco. Aplicar
el rearme sin volver a disparar `r`. Si sólo se autoriza el diagnóstico
corto, probar la misma inyección en una lectura clásica posterior de la
verificación. Retener el registro de esa prueba a través del reset de
época; etiquetar cada resultado. Registrar por
bitstream/placa/reloj/condición `W_max`, fila/cuadro, número de líneas,
máximo CS# bajo/mínimo CS# alto, número de comandos, `Δbyte_max`, valor
`727→728`, intervalos fuera de plazo, número de cuadros, primer fallo,
época/causa de reset y confirmación de primera palabra tras recuperación.
Complementar con captura DSI cuando esté disponible y foto del patrón;
las mediciones de los IOB internos son digitalizadas, no un oscilograma
del dado.

| Nivel | Casos y evidencia que se exigirán tras aprobación | Estado |
|---|---|---|
| Simulación | Modelo con pads y core fijado: CA lineal, CK y tCSM, colas/latencia y límite de página, espera en primer/medio/último beat, `ACK` aún después de retirar `CYC`, reset con cada etapa ocupada y fases relativas distintas. Verificar que el reset bloquea el falso primer ACK, incluso si aparece al liberar un dominio; `ERR` vs ACK simultáneo y ACK real de `FFFFFFFF`. Carga interrumpida en escritura/cierre/verificación; no publicar cuadro parcial. Scoreboard verifica direcciones, 64 800 escrituras y lecturas de verificación, ningún write posterior, píxeles y payload RGB/CRC/orden; permutar mitades e inyectar fila desplazada y bordes incorrectos para probar el detector. Múltiples cuadros con `W=1429` y demora forzada en el cruce 727→728. | Base PR #27: pruebas con modelo de memoria documentadas en el lector. Integración con core/pads: pendiente. |
| Síntesis y enrutado | Dos PLL/BEL y rutas, utilización, BSRAM de ambos bloques e inferencia 1W/1R, pines/estándares SiP y DSI sin conflicto, excepciones CDC justificadas, caminos de medio ciclo y setup/hold. Auditoría de fusibles LP/HS y de BANK2/pads SiP tras relectura del `.fs`. Registrar herramientas, semilla y rutas no cubiertas por STA. | Pendiente para el target nuevo. |
| Medición física | Comparar primero el target base por SRAM, luego diagnóstico corto con identidad/configuración y trazas CK/CS#/ACK. Condicionado a la puerta de §1, realizar al menos tres arranques en frío, una corrida de al menos 1000 cuadros consecutivos y un reset inyectado con una lectura pendiente (también pulsador); verificar que el primer acceso de carga y de scanout vuelve a base, nueva init DSI y recuperación de la cadencia y patrón. Conservar captura con máximos y transición 727→728. Si aparece una violación, conservar la primera traza y el límite, sin aprobar por observación visual. | Pendiente; no hay ensayo de esta integración. |

### Flujo reproducible

El target tiene salidas propias bajo `build/psram-scanout/` y carga en
SRAM con el mismo cable/pines JTAG que `configure-gowin` (FT232RL,
`TXD:CTS:RTS:RXD`, 1 MHz). Partir de Yosys 0.71, nextpnr-himbaechel
`nextpnr-0.11.1` (`62e659ed6748e9f60b2a4aa25dd4fe79a9605881`) compilado
según `scripts/build_nextpnr.sh` de la referencia con la chipdb del wheel
`apycula-0.36+psram` (SHA256
`812db054102a68c55ec68def193630b022ad749f78403dcf34fdfd8dec94249c`).
El YoWASP/Apicula del target base no aporta la entrada SiP. Tampoco es
directamente reutilizable su adaptador `apicula_mixed.py` fijado a 0.32.
La relectura del candidato de diagnóstico inspecciona los IOB SiP; la
auditoría completa del perfil LP/HS y el cierre eléctrico de la variante
de scanout siguen pendientes. Guardar CST/SDC, JSON de rutas, informes,
`.fs`/hash, versión de ROM y mediciones bajo `build/`.

## 6. Implementación y evidencia

- **Control y aislamiento:** `gateware/psram.py` conecta `GowinHyperRAM`
  al SiP y a `ppu_psram_guard`. Sólo se exportan los 13 pines del canal 0.
  Se conserva la rPLL DSI en `X55Y45/PLL` y se fija la rPLL PSRAM al
  otro sitio (`X0Y45/PLL`). El reset de memoria toma el corte asíncrono
  del supervisor, antes de su liberación sincronizada en byte; la
  liberación de memoria y vídeo se sigue verificando por dominio.
- **Carga y diagnóstico:** `gateware/targets/fpgbc_psram_scanout.py`
  conecta cargador, lector, fuente y transmisor. El perfil que produce
  bitstream mantiene `FB_VALID=0`; ejecuta comandos clásicos de carga y
  verificación. La guarda de diagnóstico es de **272 ciclos `sys2x`
  (3,400 µs)**; es un umbral provisional para caracterizar comandos
  cortos, no una identificación del SiP. El permiso de scanout sólo
  existe para un perfil explícito de síntesis/enrutado.
- **Simulación:** `make psram-test` comprobó el patrón completo, cierre
  de escritura, reinicio de carga y rechazo de una relectura corrupta.
  Con el core fijado y un modelo DDR de pads, comprobó escritura/relectura
  x8, reset con lectura pendiente y retorno a base sin ACK residual.
  Una línea aislada devolvió los 180 ACK en **763 ciclos `sys`**, bajo
  un solo CS# de **19,175 µs**. Con la guarda de diagnóstico sólo
  llegaron **24 ACK** antes del corte. `make psram-video-model` encadenó
  ese core y modelo con lector, fuente y TX: verificó dos cuadros,
  el orden de píxeles, `W_max=763` y **1166 ciclos `CLK_BYTE`** también
  en `727→728`, con la guarda extensiva sólo del banco. El modelo no mide refresco,
  temporización eléctrica ni parámetros reales del dado.
- **Síntesis/enrutado:** el target con productor de prueba pasó su
  regresión y auditoría existentes. El diagnóstico SiP se empaquetó y
  releyó con Apicula 0.36+psram; se comprobaron las dos PLL y la posición
  de los 13 IOB del canal 0. El perfil de integración quedó enrutado
  sin advertencias con la semilla **3**; nextpnr reportó **58,14 MHz**
  para `CLK_BYTE` (objetivo 55), **45,37 MHz** para `sys` (40) y
  **216,36 MHz** para `sys2x` (80). Con semilla 1 se encontró un camino
  de medio ciclo en byte de 10,11 ns y no cerró 55 MHz. El lector usa una
  `SDP` (clocks `sys`/byte) y la fuente una `DP` (byte/byte). La auditoría
  de rutas DSI verificó los 12 pads, OEN bajo control de `ISO`,
  serializadores y `IODELAY=32`. Estos
  informes no certifican todos los caminos desde BSRAM ni la ventana
  DQ/RWDS; no se publica un bitstream de scanout.
- **Placa:** pendiente. El sondeo JTAG primero encontró el adaptador
  FT232 pero `found 0 devices`; en un sondeo posterior el adaptador ya
  no estaba disponible. No se configuró la FPGA ni se midió `W_max`,
  `Δbyte` o `CS#` físico. La primera limitación de una selección
  continua es la duración observada **en el modelo**, no un fallo
  medido del SiP.

### Reproducción de los resultados

Desde la raíz de `FPGBC_pantalla`, con `FPGBC_digital_UN` en la revisión
de §1 instalado en el directorio hermano (`PSRAM_REF` permite cambiar
la ruta), ejecutar:

```sh
# En FPGBC_digital_UN: pixi install; pixi run build-nextpnr
pixi run make BUILD=build/psram-baseline test build
make psram-test
make psram-video-model
make psram-diagnostic PSRAM_BUILD=build/psram-scanout-diagnostic
make psram-route PSRAM_BUILD=build/psram-scanout-integration \
  PSRAM_FLAGS=--scanout-enable
pixi run python -B -m tools.audit.psram_scanout \
  build/psram-scanout-integration/gateware/fpgbc_psram_scanout_routed.json \
  ../FPGBC_digital_UN/scripts/apycula_psram/sip_cst_GW2AR-18C_eLQFP144P.json \
  --dsi-route
```

Los dos últimos comandos evalúan el cableado y el timing del perfil
segmentado **offline** con guarda de 272 ciclos, sin producir un bitstream.
Para reproducir el perfil de enrutado anterior de selección larga, usar
`b2c52a2` y `--scanout-enable --cs-limit-cycles 2048`.
`build/psram-scanout/sim/psram_core.vcd` recoge la
selección de 19,175 µs; `build/psram-scanout-integration/gateware/route.log`
y `timing.json` recogen los caminos reportados.

En placa, comprobar JTAG con `--detect` y continuar cuando liste la FPGA.
Cargar sólo el diagnóstico en SRAM:

```sh
pixi run openFPGALoader --cable ft232RL --pins TXD:CTS:RTS:RXD \
  --freq 1000000 --write-sram --bitstream \
  build/psram-scanout-diagnostic/fpgbc_psram_diagnostic.fs
python tools/capture/psram_scanout_status.py /dev/ttyUSB_UART
python tools/capture/psram_scanout_status.py /dev/ttyUSB_UART --arm-reset
```

`/dev/ttyUSB_UART` representa el adaptador GB Link de 3,3 V, separado
de JTAG. Guardar cada JSON. En el diagnóstico se espera `verified=true`,
`fb_valid=false`, `fault=0` y `cs_fault=false`; no se espera imagen.
Tras `--arm-reset` obtener nuevas lecturas hasta que `injected_resets`
aumente y reaparezcan `verified` y ambos indicadores `recovery_base_*`.
Después de un fallo, `r` permite rearmar sin conservar datos de la
transacción interrumpida. Para una futura prueba de scanout autorizada,
el JSON distingue `W_max_sys_cycles`, `lines_over_1429`,
`byte_max_cycles`, el último `active_to_short_cycles` y los contadores
acumulados de intervalos y payload inválidos. Registrar aparte las
trazas de la primera violación y el número de selecciones por línea.

**Decisión pendiente:** confirmar el límite de CS# del SiP o revisar la
segmentación con el cálculo de §1. El resultado de 763 ciclos del modelo
no justifica relajar la guarda en placa ni cambiar el controlador en
esta rama sin esa decisión.
