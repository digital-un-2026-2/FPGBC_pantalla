# Tarea 5 — diseño para validar el scanout segmentado en placa

**Diagnóstico clásico aprobado en placa; scanout pendiente de validar los límites del SiP.** Rama
`feature/ppu-psram-board-validation`, base y destino del PR
`origin/feature/ppu-video-source` en `199bf87` (PR #29 integrado).
[Vistas Draw.io](diagrams/system/PPU_PSRAM_BOARD_VALIDATION.drawio) ·
[PDF](diagrams/system/PPU_PSRAM_BOARD_VALIDATION.pdf).

Se reutilizan el [scanout PSRAM](ppu_psram_scanout.md) y el
[segmentador](ppu_psram_burst_segmentation.md) con sus diagramas. El caso candidato
mantiene canal 0 x8 DDR a 20 MHz de CK, `sys/sys2x` a 40/80 MHz y `CLK_BYTE` a
55 MHz; una línea lógica de 180 palabras se atiende con nueve selecciones de 20.
Se conservan `fpgbc` con `ppu_test_producer`, el diagnóstico clásico, el mapa del
framebuffer, el cierre `RX_FIN && MEM_IDLE && HIGH_OK_SYS`, y los protocolos del
lector, fuente, PHY y TX. Se propone un empaquetado explícito para placa y
observación pasiva adicional. Si el SiP obliga a cambiar los parámetros activos,
se revisarán el presupuesto y las vistas antes de adoptar otro perfil.

## 1. Orden en banco: JTAG → imagen de referencia → diagnóstico corto

1. **JTAG.** Identificar placa, revisión, marcado del SiP, alimentación, adaptadores
   y sus rutas estables (`/dev/serial/by-id/` cuando existan). Con la placa
   alimentada, masa común y los niveles correspondientes a la placa,
   verificar el FT232RL dedicado a JTAG y la cadena:

   ```sh
   pixi run openFPGALoader --cable ft232RL --pins TXD:CTS:RTS:RXD \
     --freq 1000000 --detect
   ```

   Conservar salida completa, IDCODE y estado de salida. El resultado debe
   identificar la FPGA esperada; que aparezca el FT232RL en USB no basta.
   Ante `found 0 devices`, ausencia del adaptador o error de acceso, conservar
   el primer resultado y comprobar alimentación, permisos y continuidad de
   TDI/TDO/TCK/TMS antes de repetir. El PR #28 registró `found 0 devices` y
   después ausencia del adaptador; es un antecedente, no una medición actual.
2. **Referencia.** Ejecutar `pixi run make BUILD=build/ppu-test-producer build`
   y luego `pixi run make BUILD=build/ppu-test-producer configure-gowin`.
   Guardar bitstream, SHA-256, revisión, resultado de programación, foto del
   patrón de referencia y tiempo hasta imagen. Confirmar imagen estable y
   backlight del target recién cargado; una imagen de arranque de la flash no
   acredita la referencia. Si no hay imagen, parar antes de atribuir un fallo
   a PSRAM.
3. **UART.** Usar un segundo adaptador TTL de 3,3 V, GB Link, masa común y
   115200 8N1 sin control de flujo. Comprobar loopback del adaptador separado de
   la placa, dirección y continuidad: TX FPGA pin 27 → RX adaptador, RX FPGA
   pin 28 ← TX adaptador. Verificar idle alto y tráfico `s` → paquete `0x53`
   de 33 bytes del diagnóstico actual; guardar la primera respuesta y errores
   de timeout/trama. Comprobar que el host fija explícitamente un bit de
   parada y desactiva RTS/CTS. La falta de UART por sí sola no diagnostica la
   memoria.
4. **Diagnóstico clásico.** Una vez establecidas condiciones compatibles para
   los comandos cortos (§2), ejecutar
   `pixi run make psram-diagnostic PSRAM_BUILD=build/psram-diag-board`
   con el entorno SiP fijado (§3). Cargar su `.fs` exclusivamente en SRAM:

   ```sh
   pixi run openFPGALoader --cable ft232RL --pins TXD:CTS:RTS:RXD \
     --freq 1000000 --write-sram --bitstream \
     build/psram-diag-board/fpgbc_psram_diagnostic.fs
   python tools/capture/psram_scanout_status.py /dev/ttyUSB_UART
   ```

   Consultar hasta `mem_ready=true`, `verified=true`, `fb_valid=false`,
   `fault=0` y `cs_fault=false`. `VERIFIED` acredita 64 800 escrituras
   clásicas cerradas y 64 800 relecturas de 32 bits comparadas, incluido el
   cierre final; «corto» se refiere a cada comando de una palabra. Se espera
   panel sin vídeo y ceros en métricas de vídeo. Guardar el JSON y las
   muestras de CS#. Si falla, guardar la primera traza disponible antes de
   pulsar reset o enviar `r`. Después del pase, verificar `r` también en
   diagnóstico: incremento de `injected_resets`, vuelta a base y nuevo
   `verified`, siempre con `fb_valid=false`. Esto ensaya el rearme clásico;
   el reset del lector se acredita aparte.

## 2. Evidencia del SiP y puerta de habilitación

| Fuente | Qué acredita y qué falta |
|---|---|
| [Gowin DS226](https://cdn.gowinsemi.com.cn/DS226E.pdf), tabla de combinaciones y §2.2.3 | Para `GW2AR-LV18EQ144PC8/I7`: integración de 64 Mbit, x16 agregado y PSRAM a 1,8 V. El mapa SiP y la referencia de canal 0 complementan la asignación x8. No identifica el dado del ejemplar ni publica sus límites de transacción. |
| [Gowin IPUG525](https://cdn.gowinsemi.com.cn/IPUG525E.pdf), §§3, 6–8 | El IP documenta inicialización, configuración y longitudes 16/32/64/128, con W955D8MBYA de ejemplo. No acredita un límite de ráfaga lineal ni que ese ejemplo esté montado aquí. |
| [Winbond W955K8MBYA A01-002](https://mm.digikey.com/Volume0/opasdata/d220001/medias/docus/5025/W955K8MBYA_RevA01-002_9-16-22.pdf), §§8, 9, 11, 12 | Dado relacionado. Distingue `tCSM`, los intervalos de CS# alto/recuperación y `tRP`, que es ancho de **RESET#**, no tiempo alto de CS#. No aplicar sus cotas a la placa sin identificación y aplicabilidad confirmadas. |
| [`FPGBC_digital_UN@20d2269`](https://github.com/digital-un-2026-2/FPGBC_digital_UN/tree/20d2269b6adb431608419522d1efaee63a79a0cd) | Reporta uso en placa de `GowinHyperRAM` canal 0 y aporta herramientas y asignación. No hay trazas de tiempos, geometría ni validación de servicio sostenido para esta tarea. |
| PR #29: modelo y cálculo | Simulación con ≤4 µs bajo, ≥200 ns alto y guarda de 272 ticks (3,400 µs nominales). `W_max=1357`, bajo máx. 3,200 µs, alto mín. global 625 ns; 13–14 bytes extra observados tras los útiles en selecciones dirigidas. Presupuesto: `W=1390` y CS# bajo ≤3,250 µs. El ajuste del core es fijo `2×7 CK`; ninguno de esos valores caracteriza al dado. |

**Evidencia requerida.** Registrar marcado, revisión/lote e intervalo de tensión y
temperatura del ensayo. Obtener de Gowin una especificación aplicable a ese
SiP/lote, o una identificación trazable del dado y su datasheet; citar revisión y
tabla para CS# bajo máximo y CS# alto mínimo (incluidos recuperación entre tipos
de comando, refresco y condiciones de CK), modos de latencia, arranque/reset,
capacidad por canal y fronteras de fila/página/wrap. Un ID genérico o una lectura
correcta no sustituyen esos límites.

- **Contrastar con el ejemplar.** Obtener `ID0`, `ID1`, `CR0` y `CR1` en bruto tras
  POR y tras reset, y decodificarlos según la documentación aplicable; contrastar
  latencia fija/variable, ráfaga/lineal, estado de refresco y retención. Si falta una
  herramienta de lectura compatible, se propone una variante de diagnóstico
  separada, sólo para SRAM: tras `MEM_READY` y el fence inicial, usar el
  puerto privado `core.reg` x16 en sólo lectura
  (`stb`, `adr[2:0]`, `we=0`, `ack`, `dat_r[15:0]`), sin solicitudes de datos
  simultáneas ni publicación de `FB_VALID`. Usar las direcciones 0…3 del core
  fijado, retener `stb/adr` hasta `ack` o corte y retirar `stb` en el flanco de
  término; no avanzar hasta el marcador `last` drenado en el camino de registro,
  `MEM_IDLE` y el intervalo alto confirmado. Verificar antes en el banco de pads
  la recepción del marcador de registro, orden de bytes, turnaround de RWDS,
  timeout y reset. Al terminar la secuencia el resultado queda disponible por
  `v`; un error cancela el resto de las lecturas. No escribir CR.
- **Medir comandos cortos primero.** Capturar digitalmente en la frontera IOB
  CS#, CK, DQ, RWDS y los eventos internos correlacionados: CA, último flanco CA,
  primer dato/RWDS, ACK y cierre. Medir tanto registros como escrituras y lecturas
  clásicas; confirmar la convención de conteo de latencia del dado y su
  compatibilidad con el PHY, incluidas las condiciones de refresco. Los IOB del
  SiP son internos: una traza embebida es observación digital, no medida analógica
  del dado. Si no se puede justificar la ventana DQ/RWDS con documentación,
  STA/modelo de I/O y mediciones disponibles, dejar la puerta cerrada.
- **Comprobar fronteras antes de sostener.** Enumerar los 3240 inicios de
  selección del cuadro en bytes, `0x003C0000 + 720*y + 80*k`, `0≤y<360`,
  `0≤k<9`. Contrastar el CA lineal y el tramo físico completo (CA, 80 B útiles,
  cola DDR hasta deselección) con la geometría confirmada: incluir selecciones
  alineadas, cercanas a fronteras, que las cruzan cuando sea legal, y la última
  selección de la reserva. Acotar también la cola de pad que RX descarta:
  ninguna transferencia física puede cruzar `0x00400000` ni una frontera que
  exija deselección previa. Los 14 B del modelo orientan la captura; no son una
  cota de placa. Una vez justificados los límites, contrastarlos con selecciones
  segmentadas acotadas de caracterización con la misma guarda, cierre y patrón,
  y panel retenido. En la variante de diagnóstico, tras `VERIFIED` y último
  fence, una orden ASCII `l <fila>\n` solicita **una sola** línea (`0…359`,
  decimal). Una orden inválida no inicia transacción; `v` informa aceptación,
  ocupación, término o fallo.
  El maestro de prueba sustituye al lector, usa el mismo puerto Wishbone y
  segmentador, arranca en `0x000F0000+180*fila`, avanza sólo con ACK, termina
  al ACK 179 y devuelve resultado sólo tras el cierre final. Rechazar otra
  orden mientras haya trabajo pendiente; ERR, corte o timeout invalidan la
  prueba. Recorrer las clases de alineación/frontera y la última línea por
  órdenes independientes. Una divergencia impide el ensayo sostenido.

Para caracterización y conteo pasivo se proponen dos observaciones de un bit
del segmentador, muestreadas en ↑`sys`: `SEGMENT_OPEN` cuando `ABRE` acepta
la primera lectura (`ACCEPT_READ`), y `LINE_CLOSED` al salir de `CIERRA`
con `closing && final_close`. Se cuentan entre aperturas y cierre final;
se limpian con el reset de época, sin intervenir en las transiciones.

**Decisión sobre el perfil.** No hay cotas certificadas para el dado ni mediciones
de esta placa en la base. El perfil de 20 se autoriza sólo si cumple la geometría
y estas dos desigualdades, para el intervalo de condiciones declarado:

- `CS_bajo_normal_sup < tiempo_mínimo_de_disparo` y
  `272 × T_sys2x_máx + margen_de_muestreo_y_ruta ≤ tCS_bajo_máx_SiP`.
  Cuantificar ambos extremos a partir de fase de muestreo, tolerancia del reloj,
  ruta guard→IOB y retardo de I/O. Acotar también el aislamiento si se pierde
  reloj mediante el supervisor; no inferir el tiempo de corte sólo de `CS_FAULT`.
- `CS_alto_garantizado_en_pad ≥ tCS_alto_mín_SiP` para todos los pares de
  comandos, incluida carga/verificación y arranque tras reset. Para scanout usar
  la garantía del fence `HIGH_OK_SYS` (16 periodos completos, `T_sys2x_mín`,
  con el margen de I/O aplicable), más demoras adicionales sólo si están
  demostradas; comprobar por separado el fence clásico. El mínimo simulado de
  625 ns no es una garantía de reapertura.

Si las cotas reales son incompatibles, faltan, o el perfil no deja margen para
`W≤1429`, conservar el diagnóstico que sea seguro y registrar la primera razón
que bloquea. No ampliar la guarda, alterar CR ni publicar el bitstream de vídeo
para sortear esa puerta.

## 3. Generación, auditoría y habilitación

Reutilizar la receta SiP existente: `FPGBC_digital_UN@20d2269b…`,
LiteX `5ac59f5`, Migen `e19524c`, Yosys 0.71, nextpnr-himbaechel `62e659ed`
(semilla inicial 3 para scanout), chipdb/wheel Apicula `0.36+psram` con SHA-256
`812db054102a68c55ec68def193630b022ad749f78403dcf34fdfd8dec94249c`.
Conservar ambos `pixi.lock`. En la base, `psram-route PSRAM_FLAGS=--scanout-enable`
sólo enruta; `psram-diagnostic` rechaza ese flag.

Propuesta para la segunda etapa: un objetivo explícito `psram-board-scanout`
que use la elaboración segmentada y publique `fpgbc_psram_board_scanout.fs`
sólo con una ficha de perfil revisada. La ficha debe identificar fuente/revisión
del SiP, placa y rango autorizados, parámetros y márgenes, evidencia trazable
del diagnóstico y caracterización, versión de instrumentación y estado de
aprobación. Incluir su hash y la configuración efectiva en dependencias del
build y en el manifiesto; no reutilizar productos del perfil offline ni
permitir que un flag de línea de comandos reemplace parámetros auditados.

1. Generar ROM de init, Verilog, netlist, CST/SDC y rutas en un `PSRAM_BUILD`
   dedicado. Verificar la ruta efectiva: `SCANOUT_ENABLE=1`, `SEG_WORDS=20`,
   guarda instanciada y conectada a corte, separación de 16 periodos y
   latencia/configuración documentadas. Revisar dos rPLL y BEL, spines, 13 IOB
   SiP canal 0 y BANK2 LVCMOS18, DSI LP/HS, serializadores, `ISO`, `IODELAY` y
   dos memorias de línea. Confirmar setup/hold, ambos semiciclos DSI, CDC
   intencionados y caminos PSRAM a I/O; registrar qué no cubre STA y cómo se
   justifica. Un Fmax global no sustituye esta revisión.
2. Empaquetar candidato con `gowin_pack -d GW2A-18C` del entorno SiP,
   releerlo con `gowin_unpack` del mismo entorno y auditar SiP **y** fusibles
   activos de DSI (estándares, OEN y ajustes requeridos). Reutilizar los
   verificadores de rutas y del target base adaptándolos a esta chipdb;
   `tools/audit/psram_scanout.py` sólo prueba posición de IOB SiP en
   relectura y su opción DSI audita rutas, no todos los fusibles. Publicar el
   `.fs` tras pasar ambas auditorías. Guardar comando, commit, versiones,
   semilla, ROM y hashes, JSON de rutas, relectura, informes de timing,
   ficha, manifiesto y SHA-256. Reconstruir en otro directorio y comparar
   hashes antes de programar; resolver si difieren.
3. Verificar hash y cargar ese `fpgbc_psram_board_scanout.fs` con el mismo
   `openFPGALoader … --write-sram --bitstream` del diagnóstico. Toda carga JTAG
   de esta tarea es a SRAM de configuración; nunca a flash.

Antes de programar cada variante nueva, ejecutar `make psram-test psram-segment-model`
y pruebas dirigidas para sus cambios: orden de diagnóstico
fuera de rango o durante actividad, reset durante cierre, muestras UART
truncadas o de otra época, palabra corrupta, intervalos 1165 y 1167 (en
especial `727→728`) y ACK tardío tras corte. Comprobar que se conserva la
primera evidencia y que el empaquetado rechaza ficha ausente, incompatible o
desfasada y candidato con guarda desconectada. Conservar la regresión del
target de referencia.

**Secuencia en FPGA.** Supervisor y reset → aislamiento de pads/WB/DSI →
relojes válidos y resets locales → reposo/vaciado y recuperación del dado →
`MEM_READY` → escribe y compara cuadro completo con fence clásico →
`VERIFIED && SCANOUT_ENABLE` publica `FB_VALID` → cede el puerto al lector
segmentado. La liberación de resets es por dominio; la fuente exige precarga
de línea 0 y `INIT_DONE` habilita el enlace antes de vídeo. Un fallo de memoria
invalida la época, fuerza CS# alto/RESET# bajo y DQ/RWDS en Z, bloquea
terminaciones y devuelve DSI/panel a reset. Guardar evidencia antes de rearme
explícito o de recargar la referencia. Un incumplimiento de aceptación que
no dispare la protección (p. ej. `W>1429`) termina el ensayo igualmente.

## 4. Instrumentación de aceptación y reset pendiente

**Contrato propuesto de observación.** Mantener `s`/`r` del protocolo actual
y agregar `v` para un snapshot ampliado (`0x56`, versión de 8 bits, longitud
de payload de 16 bits little-endian, payload). El host rechaza versión
desconocida, longitud incorrecta y timeout.
En `diag` (mismo reloj a 40 MHz; fuera del reset de transacciones), asociar
época de arranque, estado y primera causa con las métricas. Tomar registros en
↑`sys`/↑`sys2x`/↓`CLK_BYTE` según el evento; cruzar snapshots mediante
solicitud/acuse y registros estables, no bit a bit. Si hay cambio de época o
timeout durante la toma, descartar la muestra para aceptación y preservar el
registro del evento. La telemetría debe retener el primer fallo y el registro
de inyección a través del rearme de transacción; ante pérdida de alimentación
el registro persistente será la captura externa. Las sondas no gobiernan la
ruta de vídeo.

| Dominio | Observación y evidencia |
|---|---|
| ↑`sys` | `W=t(ACK[179])−t(lanzamiento de WB_CYC)` con ACK cualificado; guardar máximo, fila, líneas completas, líneas fuera de plazo y primer error. En cada ACK de scanout comparar `WB_ADR[29:0]` y `WB_DAT_R[31:0]` contra posición y patrón esperado. Reutilizar la función combinacional del cargador, con contadores pasivos `y[8:0]`, `j[7:0]` y dirección esperada; validar independientemente contra la fórmula RGB565 de PR #28 y una imagen esperada calculada en host. Contar cuadros de memoria completos, errores y primer esperado/recibido/dirección. Verificar 180 ACK y nueve selecciones por línea; correlacionar aperturas y cierre final con CS# en la traza, aun después de ACK 179. |
| ↑`sys2x` | Conservar extremos y disparos de CS# de la señal que alimenta el IOB (`O_psram_cs_n[0]`) durante la época, incluidas fases de carga y huecos entre líneas. Registrar primera violación y traza de selección, suficiente para correlacionar CK/CA, RWDS, primer dato, `MEM_CUT` y cierre. Aplicar margen de cuantización (hasta un periodo más tolerancia/retardo diferencial salvo cota más precisa) al comparar los extremos digitalizados con límites de pad. |
| ↓`CLK_BYTE` | Medir cada `BURST_START` asociado a `NEXT_PERIOD[9:0]` preincremento. Conservar `FRAMES`, máximo y contador saturante de intervalos fuera de 1166, primer índice/par y delta, más el valor `727→728`. `PAYLOAD_ERRORS` cuenta activas sin 1080 `VID_RD` contiguos o cortas con datos; no valida RGB565, que se compara en `sys` y en el panel. `FRAMES` sólo cuenta la vuelta completa `742→0`. |
| `diag` | Conservar fuente y contexto de primer fallo (fase, época, no sólo el código 1/2/3), datos/tiempos de la ventana de reset y primeras terminaciones de nueva época, distinguiendo carga, verificación y lector. Los `recovery_base_*` actuales, por sí solos, pueden acreditarse durante el cargador. |

**Prueba dirigida de recuperación.** Enviar `r` con scanout estable. Disparar
una sola vez al aceptar nativamente el primer beat de la línea 1
(`bus.adr=0x000F00B4`, dueño lector, `accept_read && !response`, sin ACK).
Capturar esa aceptación y el corte antes de la respuesta; registrar `MEM_CUT`,
`FB_VALID`, resets, estado de pads, solicitudes y terminaciones a ambos lados
del wrapper. Durante aislamiento/vaciado no puede haber ACK/ERR entregado al
lector ni vídeo activo de la época anulada. Verificar vuelta a base
`0x000F0000` en escritura, verificación y **primer ACK del lector** de la nueva
época con dato esperado de base (`0x001FF800`; el pendiente de línea 1 era
`0x003FF820`). Ese ACK debe corresponder a una nueva aceptación. Confirmar
nueva init, precarga, patrón y
cadencia. Capturar el primer `PIX_VALID && PIX_READY` de línea 0 en ↓`CLK_BYTE`
para confirmar RGB565 inicial. El pulsador prueba rearme manual por separado;
pulsarlo sin saber si hay un pendiente no acredita la inyección.

## 5. Matriz de aceptación en placa y cierre

| Prueba | Aprobación y registro |
|---|---|
| Tres arranques en frío | Cortar alimentación efectiva de placa/panel/SiP, sin retroalimentación por adaptadores. Volver a programar **el mismo hash** en SRAM tras cada encendido; la flash puede iniciar otra imagen antes de la carga. Guardar los tres resultados JTAG, captura `MEM_READY→VERIFIED→FB_VALID` y foto del patrón correcto tras cada carga. Comparar bordes x=0,1,358,359, fase par/impar, progresión en Y y escala 2×, usando la referencia RGB565 calculada. |
| ≥1000 cuadros consecutivos | Misma época; partir del inicio de cuadro y contar al menos 1000 cierres `742→0` (~15,75 s nominales), con al menos 1000 cuadros de memoria comprobados, sin reset, pérdida de reloj, fallos ni errores de datos o payload. Guardar snapshots de inicio/fin y traza de transiciones; comparar los contadores acumulados de toda la época, sin excluir líneas lentas. |
| Plazos | `W_max≤1429` ciclos `sys` por línea y `lines_over_1429=0`. Cada intervalo entre comienzos de ráfaga en régimen debe ser de **1166 ciclos `CLK_BYTE`**, incluido `727→728`, `742→0` y `7→8`; guardar prueba de los tres pares, máximo 1166 y cero errores. No comparar eventos de épocas distintas; registrar por separado la inicialización. |
| CS# | Duración baja y separación alta cumplen las cotas confirmadas con margen, cero disparos de guarda en operación normal, nueve selecciones por línea y colas dentro de fronteras; incluir arranque y transición entre líneas. Guardar extremos, escalas temporales e incertidumbre junto a capturas de CA/CK/RWDS y del cierre. |
| Reset con lectura pendiente | Evidencia de aceptación anterior al corte sin ACK, aislamiento sin respuestas residuales y retorno a base con el patrón y cadencia recuperados (§4). Guardar traza anterior/posterior y snapshots de ambas épocas. |

Guardar los productos en `build/psram-board-validation/`, separados por hash,
placa y ensayo: manifiesto del bitstream, fotos, logs JTAG/UART, capturas
crudas, informe de límites y resumen de aceptación con rutas y hashes. En
caso de bloqueo, dejar la tarea abierta con el primer paso fallido, valor
esperado/observado, fecha, condiciones, comando y evidencia original. Una
simulación, un enrutado conforme o un `.fs` reproducible sólo acreditan su
etapa.

## 6. Primera falla en banco

**2026-11-29 19:38:18 −05:00, paso 1 (JTAG).** Con la rama en `199bf87`,
`openFPGALoader v1.2.0` debía identificar la FPGA y devolver su IDCODE.

```sh
pixi run openFPGALoader --cable ft232RL --pins TXD:CTS:RTS:RXD \
  --freq 1000000 --detect
```

Salida del primer sondeo:

```text
unable to open ftdi device: -3 (device not found)
JTAG init failed with: unable to open ftdi device
Exit code: 1
```

El inventario USB no mostró el FT232RL ni hubo nodos `/dev/ttyUSB*`,
`/dev/ttyACM*` o `/dev/serial/by-id/`. Un segundo sondeo a las 19:38:28
repitió el error. La herramienta falló al abrir el adaptador, antes de
leer la cadena; no hay evidencia sobre el estado eléctrico de la FPGA
o de la PSRAM. Se guardaron `host-inventory.log` y `jtag-retry.log` en
`build/psram-board-validation/jtag-20261129/`.

En este intento no se programó la placa. El resultado de la reanudación
se registra a continuación.

## 7. Reanudación del banco

**2026-11-29 19:44:10 −05:00.** El host enumeró el FT232RL USB `0403:6001`.
El sondeo JTAG a 1 MHz identificó una Gowin `GW2A(R)-18(C)`, IDCODE `0x81b`,
IR de 8 bits y estado 0. La primera falla queda superada; el resultado
está en `build/psram-board-validation/jtag-20261129/jtag-retry-194410.log`.

En ese momento el único puerto serie enumerado era `/dev/ttyUSB0`,
correspondiente al mismo FT232RL de JTAG. El UART de GB Link requiere su
propio adaptador. Se generó el diagnóstico clásico y pasó la auditoría SiP
de empaquetado y relectura; eso sólo acredita el artefacto de diagnóstico.
La receta y el hash quedaron en `diagnostic-build.log` y `diagnostic.sha256`
en el mismo directorio de evidencia.

**Referencia cargada en SRAM.** La compilación y auditoría del target
`fpgbc` con `ppu_test_producer` pasaron. `configure-gowin` registró `write to
ram`, carga al 100 %, `DONE` y estado 0. SHA-256 de
`build/ppu-test-producer/fpgbc.fs`:
`bf521abfdfeb579c6fd345fe08f3b179099d11f167000e04e0578f21adb7218e`.
El registro está en `reference-program.log` y el patrón calculado para
comparar en `reference-expected.png`. El operador confirmó que aparece la
imagen de referencia en el panel; queda pendiente adjuntar la foto.

**2026-11-29 19:48:29 −05:00, UART del diagnóstico.** El inventario
(`uart-inventory.log`) mostró un solo adaptador, el mismo FT232RL de
JTAG (`0403:6001`, `/dev/ttyUSB0`). No se pudo comprobar loopback ni
obtener el snapshot del GB Link en ese momento.

**2026-11-29 19:51 −05:00, primera falla del diagnóstico clásico.** El
inventario `uart-inventory-195119.log` mostró ambos adaptadores. El UART
que respondió a `s` fue el WCH-Link `1a86:8012`, por
`/dev/serial/by-id/usb-wch.cn_WCH-Link_7C118F0600AC-if02`. Se acreditó el
enlace de extremo a extremo por GB Link al recibir el paquete de estado;
no se ensayó un loopback aislado del adaptador. El diagnóstico
`ac7c315d71936c9ea89e1510fd71c5b07955ea30c99815ec3bd6b60fa7519a04`
se cargó con `--write-sram`, `DONE` y estado 0 (`diagnostic-program.log`).
No se escribió en flash.

El primer snapshot (`diagnostic-first.json`) devolvió `verified=false`,
`fb_valid=false`, `fault=3`, `cs_fault=false`, CS# bajo máx. 80 y alto mín.
54 ciclos `sys2x` (1,000 µs y 675 ns nominales, observación digital).
Se esperaba `verified=true`, `fault=0` y `cs_fault=false`. En el RTL,
el código 3 es el fallo del cargador, consistente con una palabra de
relectura distinta de la esperada; el estado no exporta dirección, dato
esperado ni dato recibido y no permite identificar la causa física.

Después de conservar el primer snapshot, se envió un único `r` para
liberar el fallo (`diagnostic-rearm.log`). Se observó `mem_ready=true` y
`fault=0` durante el nuevo intento, y al estabilizarse se repitió
`verified=false`, `fault=3`, `cs_fault=false` (CS# 79/50 ciclos).
`injected_resets=0` es coherente con rearmar un fallo; esta orden no
acredita la prueba de reset con lectura pendiente. Las muestras del
reintento están en `diagnostic-after-rearm*.json`.

La localización y el resultado de la corrección se registran a continuación.

## 8. Localización de la discrepancia

El comando `v` v1 entrega 13 bytes de payload: bit de validez (en un byte)
y tres campos little-endian de 32 bits (dirección WB, esperado, recibido).
El registro, pasivo en ↑`sys` (`diag`), toma la primera comparación fallida
con ACK válido y sobrevive a `MEM_CUT` hasta un rearme explícito. El primer
fallo fue en `WB_ADR=0x000F0000` (byte `0x003C0000`): esperado `0x001FF800`,
recibido `0x3804001F`. Se repitió tras rearme
(`diagnostic-mismatch-settled.json` y `diagnostic-mismatch-rearm.json`).

`t` v1 añade dos ventanas diagnósticas de 96 muestras a 80 MHz, empezando
en la primera selección de escritura y la primera de lectura de la carga.
Cada muestra tiene DQ [7:0], RWDS [8], CK [9], CS# [10], enables de DQ [11]
y RWDS [12], `phy.source.valid` [13], `phy.source.last` [14] y RESET# [15].
DQ/RWDS reflejan el dato de salida cuando el FPGA conduce, o la entrada
del IOB cuando está en Z. La traza se conserva tras el corte y sólo se
sirve tras completar ambas ventanas. Son muestras digitales; no miden
ventanas analógicas de setup/hold. El capturador soporta `--failure --trace`
y guarda los dos comandos junto con el estado convencional `s`.

**Causa y ajuste.** En `diagnostic-pad-trace.json`, el último CK ascendente
de CA está en la muestra 11. El primer RWDS de lectura se ve en la 59,
48 ticks a 80 MHz después (12 CK a 20 MHz). El ajuste anterior de
`2×7 CK` empezaba a escribir en la 67 y el RX no acreditaba datos hasta
la 64, perdiendo los primeros bytes. El comportamiento medido es coherente
con las 6 latencias del [IPUG525](https://cdn.gowinsemi.com.cn/IPUG525E.pdf),
tabla 6-1, y con el valor de arranque del
[W955D8MBYA de ejemplo](https://www.mouser.com/datasheet/2/949/W955D8MBYA_85C_PKG_datasheet_A01-001_20190605-1760391.pdf).
Se cambió `GowinHyperRAM` a latencia fija `2×6 CK` y se actualizó el
modelo de pads. No se modificaron CR, relojes, pines ni la guarda de 272
ticks. Las vistas de traza y temporización de esta corrección están en el
Draw.io y PDF enlazados arriba.

**Reprueba en placa.** El diagnóstico de SHA-256
`addcac66da0ba9b016f7387d30bac4a54c2afd3abc3c35a1722c1c514609fb35`
se auditó y se cargó en SRAM (`diagnostic-latency6-program.log`).
Una segunda compilación en `build/psram-diag-latency6-repro/` produjo un
`.fs` idéntico byte a byte.
La escritura empieza ahora en la muestra 59 y los cuatro primeros bytes
aceptados por RX son `00 1F F8 00` (palabra WB `0x001FF800`).
El JSON `diagnostic-latency6.json` registró `verified=true` (64 800
escrituras y 64 800 comparaciones completas), `fb_valid=false`,
`fault=0`, `cs_fault=false`, sin discrepancia y extremos digitales CS#
94/50 ticks (1,175 µs bajo máximo / 625 ns alto mínimo).
Con `r` se inyectó un reset con una lectura clásica pendiente:
`injected_resets=1`, ambos `recovery_base_*` correctos y nueva
verificación completa (`diagnostic-latency6-recovery.json`). Se conserva
este diagnóstico en SRAM; no se escribió en flash.

**Verificación offline del ajuste.** Pasaron `psram-test`,
`psram-video-model` y el caso dirigido del segmentador con 20 palabras:
180 ACK, nueve selecciones, `W=1304` y extremos de CS# de 246/50
ticks en el modelo. El perfil segmentado sólo se enrutó (semilla 3,
`latency6-offline-route.log`): las auditorías SiP/DSI pasaron, con Fmax
reportadas de 44,46 / 292,06 / 57,69 MHz para `sys` / `sys2x` /
`CLK_BYTE`. Ninguno de esos resultados es una medición de scanout en placa.

**Puerta pendiente.** La medición establece la latencia observada del
ejemplar en este perfil; las referencias encontradas no vinculan de forma
trazable el dado instalado con límites de CS#, refresco y geometría lineal
aplicables. Falta también su lectura de ID/CR. El diagnóstico no otorga
permiso para empaquetar/cargar scanout sostenido; quedan pendientes la
caracterización segmentada y los ensayos de aceptación de §5.
