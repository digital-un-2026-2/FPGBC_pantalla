# Segmentación de lecturas PSRAM para el scanout de la PPU

**Diseño aprobado e implementado · base `b2c52a2` (PR #28) · perfil offline.**
[Draw.io editable](diagrams/system/PPU_PSRAM_BURST_SEGMENTATION.drawio) ·
[PDF](diagrams/system/PPU_PSRAM_BURST_SEGMENTATION.pdf)

Este documento conserva el perfil offline del PR #29 con latencia 7.
Para la corrección de latencia y sus resultados en placa, ver
[Tarea 5 — validación en placa](ppu_psram_board_validation.md).

## Requisitos y decisión propuesta

El lector sigue emitiendo una sola ráfaga Wishbone de **180 × 32 bits** por línea. En
el puerto privado, después del selector de propietario carga/scanout, se abre y se
cierra el ciclo Wishbone hacia `GowinHyperRAM` por segmento. La carga y la
verificación clásicas pasan por su ruta actual. Se conservan el mapa, la reserva,
el orden de píxeles, los relojes, el PHY, el lector, la fuente y el transmisor.
El presupuesto repetible es **1429 ciclos `sys`**, desde el flanco que activa
`WB_CYC` del lector hasta el flanco de su ACK 179.

| Magnitud | Estado y uso |
|---|---|
| SiP `GW2AR-LV18EQ144PC8/I7` | [DS226](https://cdn.gowinsemi.com.cn/DS226E.pdf) confirma la integración x16 agregada, 64 Mbit y 1,8 V; se usa canal 0 x8. [IPUG525](https://cdn.gowinsemi.com.cn/IPUG525E.pdf) documenta el IP Gowin y un dispositivo de ejemplo. Ninguna referencia identifica aquí el dado ni verifica `tCSM`, recuperación entre lecturas, geometría de ráfaga/página o CR de esta placa. |
| `CS#` bajo y alto offline | Adoptar **≤4 µs bajo** (320 ciclos `sys2x`) y **≥200 ns alto** (16 periodos completos `sys2x`) como requisitos de simulación. `tCSM` se toma como referencia del [Winbond W955K8MBYA](https://mm.digikey.com/Volume0/opasdata/d220001/medias/docus/5025/W955K8MBYA_RevA01-002_9-16-22.pdf); se adopta conservadoramente su referencia de `tRP` como separación también para lecturas del modelo. Son hipótesis para este SiP. |
| Guarda de fallo | Conservar `ppu_psram_guard` con umbral provisional de **272 ciclos `sys2x` (3,400 µs)** en el perfil segmentado. En una selección normal se exige cierre antes de ese umbral y cero disparos. La guarda sigue forzando `MEM_CUT` ante fallo; su salida no certifica un cierre normal. Confirmar su margen de detección y ruta antes de cualquier uso físico. |
| Perfil offline | **16 palabras** (11 × 16 + 4) supera el plazo con la confirmación conservadora. El perfil usa **20 palabras** (9 × 20): presupuesto de diseño de **1390 ciclos `sys`**, con 39 ciclos de margen y `CS#` bajo presupuestado ≤3,250 µs. Los resultados con core y pads están en §4. |

## 1. Protocolo y cierre físico

Referencias vigentes: [scanout PR #28](ppu_psram_scanout.md), [lector PR #27](ppu_framebuffer_reader.md),
[fuente](ppu_video_source.md), diagramas `FPGBC_PSRAM_SCANOUT`, `FPGBC_TOP`,
`PPU_FRAMEBUFFER_READER`, `PPU_VIDEO_SOURCE`, `MIPI_TX`, `LINK_FSM` y `FRAME_TIMING`.
La revisión operativa de LiteX se verificó en el lock y el entorno de `FPGBC_digital_UN`:
[`5ac59f5`](https://github.com/enjoy-digital/litex/tree/5ac59f5ee3775a136401e34cc4d1ec55f4fb3e09),
[`gowin_hyperram.py`](https://github.com/enjoy-digital/litex/blob/5ac59f5ee3775a136401e34cc4d1ec55f4fb3e09/litex/soc/cores/ram/gowin_hyperram.py),
[`hyperbus.py`](https://github.com/enjoy-digital/litex/blob/5ac59f5ee3775a136401e34cc4d1ec55f4fb3e09/litex/soc/cores/hyperbus.py)
y [`stream.py`](https://github.com/enjoy-digital/litex/blob/5ac59f5ee3775a136401e34cc4d1ec55f4fb3e09/litex/soc/interconnect/stream.py).
El envoltorio local es [`gateware/psram.py`](../gateware/psram.py).

1. `HyperRAMWishboneFrontend`: `req_valid = cyc & stb & !pending_read & !pending_write`.
   `CTI` sólo forma `req_burst`. En `HyperRAMCore`, para Wishbone, el
   predicado `read_burst` incluye `| ~bus_we`; una siguiente lectura válida y
   adyacente puede continuar con `CTI=111`. El frontend permite aceptación y
   respuesta en el mismo flanco y puede emitir un ACK de un `pending_read` aun
   si se retira `CYC`.
2. En el ↑ que confirma el último ACK útil del segmento, el segmentador entra
   en `CIERRA`. **Desde ese flanco bajan `raw_bus.cyc/stb`**. El lector
   puede presentar ya la dirección siguiente con su ciclo lógico todavía alto.
   El frontend termina el pendiente, si existía, en ese mismo flanco.
   Al quedar `req_valid=0`, ninguna palabra adyacente se acepta: el siguiente
   dato reunido en `DAT-READ` (o el beat de `DAT-READ-DRAIN` tras una única
   palabra) lleva al core a `END`. Aunque `DAT-READ` ponga `rsp_valid`, sin
   pendiente ni nueva aceptación no da crédito Wishbone.
3. En `END` cesa `source.valid` del core; los elementos TX ya en vuelo salen
   por `tx_cdc` y `tx_fifo`. Al agotarlos, el PHY sale de `RUN` hacia `END`:
   CS# sube por la ruta normal al pad y el PHY emite un único marcador RX
   `last` con `valid/ready` antes de regresar a `IDLE`. Este es el cierre
   físico. `END=9` del core comienza **antes** de que suba CS#, por lo que no
   representa nueve ciclos altos en el pad.
4. RX sigue aceptando bytes en `rx_fifo → rx_cdc → dat_rx_conv`, sin devolver
   ACK al lector en `CIERRA`. `StrideConverter` pasa `last` al
   `_UpConverter`, que lo usa para vaciar incluso una palabra parcial y volver
   a posición cero. Esperar el **consumo de la salida** marcada
   `valid && ready && last` del conversor en `sys` (`RX_FIN` retenido por
   segmento). Las palabras completas o parciales por detrás del último ACK
   son descartes. `!valid` por sí solo puede ser un hueco antes del marcador.
5. Permitir otro `ABRE` únicamente con `RX_FIN`, `MEM_IDLE` existente y
   `HIGH_OK_SYS`, además de permiso de época y solicitud legal. `MEM_IDLE`
   requiere `MEM_READY`, core en `IDLE`, `phy_idle` sincronizado (PHY en
   `IDLE`, TX y RX locales sin `valid`, `raw.cs_n[0]=1`, CK en reposo), RX
   sin `valid` en `sys` y 16 ↑`sys` consecutivos de quietud. `RX_FIN` se
   limpia al autorizar cada apertura; se arma por la aceptación nativa de
   esa selección. Para la primera apertura tras carga se usa el fence ya
   completado por el cargador, incluido `MEM_IDLE`, y se exige `HIGH_OK_SYS`.

`HIGH_OK` es un nivel de `sys2x`: observar `O_psram_cs_n[0]` alto durante 16
periodos completos (16 flancos adicionales al primer muestreo alto), con
`MEM_CUT=0`; reiniciar al observar bajo o al invalidar la época. Cruzarlo por
dos FF a `sys`; el nivel continúa alto hasta la próxima selección. Cada
reapertura exige también el marcador **nuevo** de su selección, de modo que un
alto sincronizado de una selección anterior no habilita una reapertura. Contar
desde el CS# de la frontera de pads (`raw.cs_n[0] | MEM_CUT`), no desde la
FSM `END`. El intervalo alto corre en paralelo al cierre de RX y a la
confirmación de quietud. No cortar CS# en los pads para segmentar.

## 2. TOP, datapath y control

| Interfaz | Dirección y validez |
|---|---|
| Wishbone del lector (`↑sys`) | Entrada al segmentador: `WB_CYC`, `WB_STB`, `WB_WE=0`, `WB_ADR[29:0]` en palabras, `WB_SEL[3:0]=1111`, `WB_DAT_W[31:0]=0`, `WB_CTI[2:0]=010` salvo 179 (`111`), `WB_BTE[1:0]=00`. Salida: `WB_ACK`, `WB_ERR`, `WB_DAT_R[31:0]`. El lector retiene la petición hasta terminación, incluso durante el fence. |
| `raw_bus` (`↑sys`) | Hacia el core: los mismos campos, salvo `cyc/stb` cualificados por estado y propietario; se puede marcar `cti=111` en el último beat físico para describir el ciclo local. Desde el core: `ack` y `dat_r[31:0]`, además de `accept_read` y las condiciones de estado del core. `reg.stb` queda inactivo durante scanout. |
| Cierre y seguridad | Desde pads/PHY (`↑sys2x`): CS#, CK y estados locales; a control (`↑sys`): `HIGH_OK_SYS`, `MEM_IDLE`, `RX_FIN`, `MEM_READY`, `MEM_CUT`. Se mantienen los resets y la prioridad de corte del envoltorio. No se cruza el bus de datos fuera de las FIFO existentes. |
| Salida de vídeo | El lector mantiene `PIX_VALID`, `PIX_RGB565[15:0]`, `PIX_READY`; el transmisor mantiene `VID_REQ`, `VID_LINE_RDY`, `VID_WORD[15:0]`, `VID_RD`. Píxeles en ↓`CLK_BYTE`; los contratos ↑/↓ de fuente y enlace siguen vigentes. |

**Flujo.** Esperar solicitud y fence → cargar longitud → abrir y aceptar
primera dirección → avanzar sólo con ACK válido → al último ACK físico,
aislar `raw_bus`, esperar cierre/drenaje/separación → si la línea sigue
pendiente, abrir con su dirección actual; si terminó, esperar nueva línea.
Error o reset tienen prioridad en cualquier paso.

**Datapath (`↑sys`).** `LINE_BEAT[7:0]` es el índice de la palabra pendiente
(0…179; 180 señala cierre final); `SEG_LEFT[4:0]` cuenta palabras útiles pendientes de la selección
(hasta 20 en el perfil propuesto). Cargar `min(N, 180 − LINE_BEAT)` al
autorizar `ABRE`; decrementar sólo con `ACK_OK`. `SEG_LEFT==1` y
`LINE_BEAT==179` identifican los finales. No adelantar ni almacenar una
dirección adicional: `raw_bus.adr` copia `WB_ADR`. El lector lleva la
dirección desde `0x000F0000 + 180*y + j` y la avanza una vez por ACK; ni los
descartes ni la separación mueven ese índice. Tras el ACK 179 el lector
publica y baja su ciclo; la FSM aún debe completar `CIERRA`. El segmento
parcial usa exactamente la longitud restante (`j=176…179` con 16); ni se
rellena ni se vuelve a pedir una palabra ya respondida.

**Control (`↑sys`, reset activo alto).** Salidas de permisos por estado;
`ACK_OK`, `ERR`, terminales y enables cualificados tienen lógica Mealy:

| Estado | Acciones y transición |
|---|---|
| `ESPERA` (inicial) | `raw_bus.cyc/stb=0`, `LINE_BEAT=0` al comenzar línea. Solicitud legal, dueño lector y fence disponible → cargar `SEG_LEFT`, limpiar `RX_FIN`, `ABRE`. |
| `ABRE` | Pasar la primera petición al core en `IDLE`; misma dirección hasta aceptación. `accept_read` → `LEE`. Primer ACK se espera posteriormente. |
| `LEE` | Pasar petición sólo mientras el core está en comando, latencia o lectura de la selección aceptada. `ACK_OK = raw_bus.ack && raw_bus.cyc && raw_bus.stb && permiso && !error`. Pasar el dato en ese flanco, actualizar índices; terminal de segmento → `CIERRA`. `END/IDLE` prematuro → `FALLO`; la máscara de estado impide que la petición pendiente inicie un nuevo CA sin fence. |
| `CIERRA` | `raw_bus.cyc/stb=0`, `WB_ACK=0`; retener `LINE_BEAT` (180 al final). Registrar `RX_FIN`. Con fence completo: volver a `ESPERA` si terminó; si continúa y la solicitud es legal, cargar resto y volver a `ABRE`. |
| `FALLO` | Enclavar causa, inhibir aperturas y esperar rearme de época. En operación, la detección síncrona puede terminar el beat pendiente con `WB_ERR=1, WB_ACK=0`; fallo tras el último ACK o corte ya activo invalida la época y no fabrica una terminación. |

El contador de tiempo del watchdog de línea sigue el **ciclo lógico** (incluye
huecos; aborto a 2048 ciclos según el perfil base), no cada segmento. Detectar
también pérdida del cierre tras ACK 179: reutilizar el contador desde ese
flanco, con aborto offline a 64 ciclos sin fence (el objetivo de servicio
sigue siendo 32). El camino de fallo se enclava en el dominio que
conserva diagnóstico; el reset común aísla pads, anula las respuestas,
invalida `FB_VALID` y reinicia lector, fuente y enlace. `ERR` domina sobre
ACK, incluso si llega un ACK interno simultáneo; `FFFFFFFF` sigue siendo
un dato válido. Si el corte/reset ya se asertó no se espera entregar `ERR`.
El reset cancela la línea y la época también entre segmentos: se vacían ambos
lados de las FIFO CDC, frontend, core/PHY y conversores con los resets de
`sys`/`sys2x`, y se conserva la secuencia de arranque, cuarentena y recarga
del PR #28. No hay reintento del segmento tras un fallo; la nueva época
arranca en la base. Ninguna palabra descartada publica una línea parcial.

La reserva útil sigue en `[0x003C0000, 0x003FF480)`; la cola no asignada es
de 2944 B. Para la última selección también acotar **los bytes de pad**,
incluidos los que no se capturan en RX, antes de `0x00400000`. La forma del
CA es lineal; cualquier frontera de ráfaga del dado que requiera otro corte
obliga a recalcular cantidad de segmentos, colas y plazo.

## 3. Presupuesto de una línea

`sys=40 MHz`, `sys2x=80 MHz`; cuatro fases del PHY → `CK=20 MHz`. En x8
DDR se transmite un byte por `Tsys=25 ns`, o 4 ciclos por palabra útil.
La latencia fija del core es `2×7 CK` nominales, contada desde un CK antes
del final del comando. Su `LATENCY-WAIT` encola 26 slots tras seis bytes CA
(`cycles=0…25`). Por tanto se cuentan **6 slots CA + 26 slots de espera**
hasta el primer slot de datos del modelo, sin cobrar nuevamente el CK
solapado. Esto describe el modelo/ajuste del controlador, no el CR del SiP.

**Evidencia base:** en `build/psram-burst-design-base/sim/psram_core.vcd`
de la ráfaga sin segmentar, restando
el ↑ del ACK 179, se observa `END` a +4 ciclos, CS# alto a +9,75, `last`
de entrada RX visible a +11, consumido a +12, core `IDLE` a +13 y
`MEM_IDLE` a +29. Pasan **14 bytes** en el pad después de los 720 útiles
(el marcador es interno al PHY). El final de RX no se puede inferir de
la subida de CS#. El ACK inicial se muestrea 46,5 ciclos tras la
solicitud de banco en ↓ (46 desde la aceptación nativa); los restantes
llegan cada cuatro ciclos. Son datos de la **base**, no del segmentador.

| Tramo | Asignación de diseño (`Tsys`) | Justificación y referencia en la traza |
|---|---:|---|
| Permitir/aplicar solicitud → CS# bajo | 7 | Incluye registro `ABRE`, alta de `raw_bus`, aceptación, TX CDC y alineación CK. En la base: 5,25 desde solicitud en ↓, 4,75 desde aceptación. |
| CS# bajo → CA → primer slot de datos | 34 | 2 de setup/alineación, 6 de CA, 26 de espera; base: 33,5 hasta el primer flanco de datos. |
| Datos útiles de un segmento | `4n` | `n` palabras. El último slot se cuenta completo. |
| Fin del último slot → ACK de cierre | 5 | Recepción DQ/RWDS, RX FIFO/CDC, conversión y flanco WB; base: 3,75. |
| ACK → `END` → CS# alto | ≤11 | Presupuestar hasta 5 para la siguiente palabra especulativa y 6 para vaciar TX y deseleccionar; base: 4 + 5,75. Se carga a **CS# bajo**. |
| `END`/CS# alto → fence | En paralelo | Desde `END`: 9 ciclos hasta `IDLE`. `last` y salida RX consumida, sincronización de `phy_idle`, chequeos de quietud: reservar hasta ACK+15 para que arranque la quietud, luego 16 ciclos. Separación alta: 8 `sys` de pad, más muestreo/2 FF, en paralelo con quietud. Base: `MEM_IDLE` a ACK+29. |
| ACK → autorización del siguiente segmento | 32 | Incluye todo el cierre anterior y un ↑ para decisión cuando califica el fence. Para sumar, trazar la autorización como flanco de referencia: la asignación de 7 desde esa autorización hasta CS# tiene margen para el arranque. |

La asignación es una **envolvente de diseño para verificar** con el core
fijado, fases de reloj y modelo de pads. No es una WCET demostrada ni
incluye una demora de dispositivo superior a la del modelo. Para el primer
segmento se cuenta desde el lanzamiento de `WB_CYC`; para los demás desde
la autorización de reapertura. Para `k` selecciones:

- `W_presup = 720 + k×46 + (k−1)×32`. Cierre final fuera de `W`; reservar
  hasta otros 32 ciclos para cerrar toda la línea físicamente. Ese último
  fence se ejecuta mientras se publica/descarga la línea y antes de que el
  lector pueda pedir la siguiente.
- `CS_bajo_presup(n) = 34 + 4n + 5 + 11 = 50 + 4n` ciclos `sys`.
  Vale para los tamaños de la tabla (≥2 palabras); si se prueba `n=1`,
  comprobar aparte `DAT-READ-DRAIN` y su descarte.

| Segmento máximo | Selecciones | `W_presup` | Hasta concluir último fence | `CS#` bajo máximo presupuestado |
|---:|---|---:|---:|---:|
| 16 (64 B) | 11×16 + 4 | 1624 (40,600 µs) | 1656 | 114 ciclos, 2,850 µs (parcial: 66, 1,650 µs) |
| 19 (76 B) | 9×19 + 9 | 1468 (36,700 µs) | 1500 | 126 ciclos, 3,150 µs |
| **20 (80 B)** | **9×20** | **1390 (34,750 µs)** | **1422** | **130 ciclos, 3,250 µs** |
| 21 (84 B) | 8×21 + 12 | 1390 (34,750 µs) | 1422 | 134 ciclos, 3,350 µs |

**Primera limitación de 16:** aun extrapolando los valores de la traza base
sin cargar un flanco adicional de control, `720 + 12×43 + 11×29 = 1555`
ciclos. Con 43 ciclos por selección ajenos a datos, quedan `193/11 ≈17,55`
ciclos por hueco para cumplir 1429, frente a 29 observados hasta `MEM_IDLE`.
La limitación es la repetición de CA/latencia y del fence, no el tiempo bajo
de un segmento de 16 en el modelo. Se propone 20 por dar el mismo número
de selecciones que 21 y más margen bajo la guarda (150 ns presupuestados).
Si aparecen `W>1429`, un cierre fuera de cota o un disparo de guarda,
registrar la primera divergencia y volver a revisión antes de cambiar PHY
o relojes.

## 4. Verificación con core y pads

Usar el core fijado exportado por
[`export_core.py`](../sim/integration/ppu_psram/export_core.py), el
[modelo de pads DDR](../sim/integration/ppu_psram/psram_core_TB.v) y el
lector/fuente/TX vigentes. Mantener la guarda de 272 activa para las
pruebas segmentadas. El modelo no incluye retención, refresco, ventanas
eléctricas ni una geometría de fila confirmada; patrones que cruzan
direcciones no validan esos aspectos del dado.

| Caso | Estímulo / criterio |
|---|---|
| Segmentos completos y parciales | 20: nueve CA por línea. 16: once CA de 16 y uno de cuatro (exceso previsto de plazo, comprobar orden y cierre igualmente). Dirigido de una palabra para `DAT-READ-DRAIN`. Decodificar CA, comparar dirección inicial con el siguiente `WB_ADR` pendiente; probar extremos de línea y cuadro, y las distintas alineaciones de la reserva. |
| Esperas en el límite | Retrasar permiso inicial, `HIGH_OK_SYS` o confirmación de RX después del último ACK en pruebas dirigidas; `WB_CYC/STB` y `WB_ADR` del lector se mantienen, `raw_bus.cyc/stb=0`, cero ACK y cero CA durante la espera. Verificar que un `!valid` antes de `last` no habilita apertura. Inyectar cierre prematuro dentro de un segmento: fallo sin reapertura automática. |
| Medición en pads | Tomar flancos reales de `O_psram_cs_n` y contar bytes CK/DQ por selección: bajo ≤4 µs y cierre antes de la guarda; alto ≥200 ns también entre líneas. Correlacionar último ACK, entrada en `END`, subida del pad, marcador consumido y siguiente CA. Variar fase sys/sys2x y sys/byte. Probar guarda con una selección prolongada, verificando corte y ausencia de ACK nuevo. |
| Scoreboard WB | En cada ↑: exactamente 180 ACK válidos por línea, ningún ACK fuera de fase de datos, direcciones en orden, datos no simétricos por beat y palabra `FFFFFFFF` real. Contrastar todo ACK con aceptación nativa (previa o simultánea), contar/desmenuzar la cola descartada y verificar que `last` no llega al lector ni se mezcla con la primera palabra siguiente. |
| Reset y error | Inyectar reset después de `accept_read` del primer beat de un segmento, antes del ACK, y durante `CIERRA` con TX/RX no vacíos o CS# aún bajo; variar fase/liberación. Inyectar error junto a ACK y en el fence. Comprobar máscaras, cero ACK/ERR residuales, no publicación de línea parcial y primera lectura y primer píxel desde base en nueva época. |
| Dos cuadros consecutivos | 720 lecturas lógicas, 129 600 ACK y 6480 selecciones del perfil 20 **asociadas a los dos cuadros**, identificando aparte la precarga del tercero; `W_max≤1429`, validar todos los píxeles y copias. En ↓`CLK_BYTE` medir `BURST_START` y `NEXT_PERIOD` anterior al incremento: **cada intervalo de 1166 ciclos**, también `727→728`, `742→0`, `7→8`; capturar el siguiente comienzo tras el segundo cuadro para medir su vuelta. 720 activas con 1080 `VID_RD` contiguos y 23 cortas sin `VID_RD` por cuadro; tratar `CLK_PRE` de arranque y reset por separado. En la prueba negativa, retener la entrega de píxeles de la nueva línea 0 hasta pasar el arbitraje para que el detector registre primero `727→728`; así la precarga no oculta la demora. |

### Resultados

- **Calculado:** tablas anteriores. Para 20 palabras, presupuesto de 1390
  ciclos `sys` frente a 1429, CS# bajo presupuestado ≤3,250 µs.
- **Simulado, segmentado:**

  | Perfil | Selecciones / ACK por línea | Servicio `sys` | Mayor CS# bajo | Menor CS# alto |
  |---|---:|---:|---:|---:|
  | 20 palabras, dos cuadros a 0/0 y 3,125/9 ns | 9 / 180 | **1340** máx. (33,500 µs) | 254 ticks (3,175 µs) | **50 ticks (625 ns)** |
  | 20 palabras, dos cuadros a 6,250/4 ns | 9 / 180 | **1357** máx. (33,925 µs) | **256 ticks (3,200 µs)** | 52 ticks (650 ns) |
  | 16 palabras, banco dirigido | 12 / 180 | **1556** (38,900 µs) | 222 ticks (2,775 µs) | 50 ticks (625 ns) |

  Ambos perfiles conservan la guarda de 272 ticks `sys2x`; no dispara en
  las selecciones segmentadas normales. Se comprobó orden, rangos CA,
  descarte y reanudación (también con una sola palabra), esperas de la
  confirmación de RX y del permiso de separación, `ERR` y reset con
  aceptación pendiente y al cerrar. Los dos cuadros por fase mantuvieron
  todos los intervalos de **1166 `CLK_BYTE`**, incluido `727→728`.
  Las fases de la tabla son desplazamientos para `sys2x`/`CLK_BYTE`.
  El máximo global, 1357 ciclos, deja 72 de margen. En la prueba negativa, el primer
  intervalo fuera de cadencia fue `727→728`, con 1529 ciclos tras retener
  la nueva línea 0 hasta después del arbitraje nominal.

  En `psram_segmented.vcd`, tras el ACK 20 de la línea dirigida sin espera:
  `raw_bus.cyc/stb` bajan en ese ↑; `END` a +4, CS# alto a +9,75,
  `RX_FIN` a +13, `HIGH_OK_SYS` a +20, `MEM_IDLE` a +29, siguiente
  `raw_bus.cyc/stb` a +30 y próximo CS# bajo a +34,75 (en ciclos `sys`).
  En esa línea, cada reapertura a ACK terminal tomó 122 ciclos `sys`,
  y cada ACK terminal a la siguiente reapertura tomó 30.
  En las selecciones dirigidas de 20 se observaron 13–14 bytes físicos
  especulativos; la última de la reserva terminó en el offset exclusivo
  `0x003FF48D`, dentro del canal.
- **Simulado, base sin segmentar:** 180 ACK en `W=763` y CS# bajo de
  19,175 µs; con guarda 272 hubo corte a los 24 ACK. La regresión del
  cargador verificó 64 800 palabras, rearme y rechazo de corrupción.
- **Síntesis y enrutado offline:** semilla 3 y auditoría de los 13 pines
  SiP, dos rPLL y rutas DSI, sin cambios en PHY ni relojes. nextpnr
  reportó 57,68 MHz para `CLK_BYTE` (objetivo 55), 48,32 MHz para el reloj
  `diag_clk` compartido con `sys` (40) y 266,24 MHz para `sys2x` (80).
  El diagnóstico clásico también se empaquetó y pasó la auditoría de
  relectura de sus IOB. El informe de rutas no mide la ventana eléctrica
  de DQ/RWDS.
- **Medido en placa:** pendiente. Antes de habilitar un perfil sostenido,
  confirmar identidad/configuración, límites bajo/alto, geometría y latencia
  para el SiP real; cerrar temporización y contrastar el diagnóstico corto
  con medidas. El perfil segmentado queda como prueba offline mientras
  esos límites no estén confirmados.

### Reproducción

Con el entorno SiP fijado por el [PR #28](ppu_psram_scanout.md):

```sh
make psram-test psram-video-model psram-segment-model \
  PSRAM_BUILD=build/psram-segmentation-confirmed
vvp -N build/psram-segmentation-confirmed/sim/core-272.vvp \
  +segmented +video +phy_phase_ps=6250 +byte_phase_ps=4000
make psram-route PSRAM_FLAGS=--scanout-enable \
  PSRAM_BUILD=build/psram-burst-segmented-route
pixi run python -B -m tools.audit.psram_scanout \
  build/psram-burst-segmented-route/gateware/fpgbc_psram_scanout_routed.json \
  ../FPGBC_digital_UN/scripts/apycula_psram/sip_cst_GW2AR-18C_eLQFP144P.json \
  --dsi-route
```

La traza dirigida queda en `build/psram-segmentation-confirmed/sim/psram_segmented.vcd`.
`psram-route` genera JSON e informes; `psram-diagnostic` no acepta el
perfil de scanout y sólo empaqueta el diagnóstico clásico.
