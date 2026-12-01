# PPU_FRAMEBUFFER_READER — lector de framebuffer RGB565

[Draw.io editable](diagrams/video_source/PPU_FRAMEBUFFER_READER.drawio) ·
[PDF](diagrams/video_source/PPU_FRAMEBUFFER_READER.pdf) ·
[Contrato de la fuente](ppu_video_source.md)

El lector recorre un framebuffer fijo de 360×360 RGB565 en orden de filas.
Lee una línea en `sys`, la publica en un búfer de doble reloj y entrega sus
360 píxeles al puerto de entrada en `CLK_BYTE`. `ppu_video_source` conserva
sus dos bancos, el escalado ×2 y la interfaz a `MIPI_TX`. El lector carece de
`INIT_DONE`, marcas de línea/cuadro y realimentación desde el transmisor:
precarga desde reset y empieza cada cuadro inmediatamente después de la línea
359. El [lector RTL](../rtl/video_source/ppu_framebuffer_reader.v) y su
[coordinador de reset](../rtl/video_source/ppu_framebuffer_reset.v) se
verifican con un modelo de memoria. El target de placa conserva el
productor de prueba; los módulos nuevos se elaboran en sus bancos.

## 1. Protocolo confirmado en la referencia

- [SoC, revisión `20d2269`](https://github.com/digital-un-2026-2/FPGBC_digital_UN/blob/20d2269b6adb431608419522d1efaee63a79a0cd/soc/FPGBC_unal_target.py#L70-L150):
  `sys` nominal de 40 MHz. El CLI por defecto usa 16 KiB de RAM interna.
  Con `--integrated-main-ram-size 0` instala `self.hyperram.bus` como
  `main_ram` de 4 MiB y selecciona `clk_ratio="2:1"` (`sys2x` a 80 MHz).
- El [lockfile](https://github.com/digital-un-2026-2/FPGBC_digital_UN/blob/20d2269b6adb431608419522d1efaee63a79a0cd/pixi.lock)
  fija LiteX en `5ac59f5ee3775a136401e34cc4d1ec55f4fb3e09`. En esa versión
  [`GowinHyperRAM`](https://github.com/enjoy-digital/litex/blob/5ac59f5ee3775a136401e34cc4d1ec55f4fb3e09/litex/soc/cores/ram/gowin_hyperram.py)
  selecciona por defecto `chip=0`, `data_width=8` para el PHY, aunque la
  plataforma declare 16 pines DQ para dos chips. El
  [`HyperRAMCore`](https://github.com/enjoy-digital/litex/blob/5ac59f5ee3775a136401e34cc4d1ec55f4fb3e09/litex/soc/cores/hyperbus.py)
  expone Wishbone de **32 bits**, con `addressing="word"`,
  `with_bursting=True`, latencia inicial 7 en modo fijo y `cs_high_cycles=9`.
  El puerto interno de registros de configuración de 16 bits es independiente.
- La [`Interface`](https://github.com/enjoy-digital/litex/blob/5ac59f5ee3775a136401e34cc4d1ec55f4fb3e09/litex/soc/interconnect/wishbone.py#L26-L75)
  reduce los 32 bits de dirección de byte a `ADR[29:0]`. No hay `STALL`.
  El frontend genera `ACK` y `DAT_R` a partir de la respuesta nativa; la
  aceptación nativa `req_valid && req_ready` puede ser anterior a `ACK` o
  coincidir con él en la continuación. No está expuesta al maestro. El
  frontend retiene como máximo una lectura pendiente y no genera `ERR` para
  la memoria; el puerto del lector sí admite una terminación `ERR` del modelo
  o de un interconector que la exponga.

## 2. Organización de memoria e interfaces

`FB_BASE` es una constante de elaboración, alineada a cuatro bytes. Para el
modelo se fija `0x403C0000`, dentro de la ventana `main_ram` de referencia
(`0x40000000…0x403FFFFF`); no constituye una reserva de firmware. El target
añade el esclavo sin `strip_origin` (por defecto `False` en
[`add_slave`](https://github.com/enjoy-digital/litex/blob/5ac59f5ee3775a136401e34cc4d1ec55f4fb3e09/litex/soc/integration/soc.py#L843)).
El contrato del lector usa direcciones del bus del SoC. Un modelo con un
array desde cero resta `FB_BASE >> 2` después de comprobar el rango.

| Magnitud | Organización |
|---|---|
| Píxel `(x,y)` | `byte = FB_BASE + 720*y + 2*x`; `R[15:11]`, `G[10:5]`, `B[4:0]`. |
| Palabra `j` de la línea `y` | `WB_ADR = (FB_BASE >> 2) + 180*y + j`, `j=0…179`. |
| Orden de las mitades | `DAT_R[15:0] = P(2j,y)`; `DAT_R[31:16] = P(2j+1,y)`. Bytes en orden ascendente: bajo y alto de P par, bajo y alto de P impar. Ejemplo `F800`, `001F` → bytes `00 F8 1F 00` → palabra `0x001FF800`. |
| Límites | Stride de 720 bytes sin relleno; 64 800 palabras, 259 200 bytes (`0x3F480`). Primera/última `WB_ADR` de prueba: `0x100F0000` / `0x100FFD1F`. |

Direcciones de puertos relativas a `ppu_framebuffer_reader`:

| Puerto | Dir. | Bits | Dominio / contrato |
|---|---|---:|---|
| `CLK_SYS`, `RST_SYS` | E | 1 c/u | `↑CLK_SYS` para Wishbone y escritura. Reset activo alto, aserción común, liberación local sincronizada. |
| `WB_CYC`, `WB_STB` | S | 1 c/u | Altos durante la ráfaga de la línea, salvo reset; califican cada respuesta muestreada en ↑. |
| `WB_ADR`, `WB_WE` | S | 30, 1 | Dirección de palabra; `WE=0`. |
| `WB_SEL`, `WB_DAT_W` | S | 4, 32 | `SEL=1111`, `DAT_W=0`. |
| `WB_CTI`, `WB_BTE` | S | 3, 2 | `010` en `j=0…178`, `111` en `j=179`; `BTE=00` (lineal). |
| `WB_ACK`, `WB_ERR`, `WB_DAT_R` | E | 1, 1, 32 | Sólo se toman en ↑ con ciclo y strobe activos. `ERR` tiene prioridad sobre `ACK`; se abandona la línea y se espera reset. |
| `CLK_BYTE`, `RST_BYTE` | E | 1 c/u | `↓CLK_BYTE` para píxeles, `↑CLK_BYTE` para el puerto de lectura. Reset activo alto, común al encuadre. |
| `PIX_VALID`, `PIX_RGB565` | S | 1, 16 | Transferencia en ↓ con `PIX_READY=1`; mantener ambos hasta aceptación si se ofrece un píxel. Dato cero si inválido. |
| `PIX_READY` | E | 1 | Permiso nivelado de `ppu_video_source`; no es un pulso de fin de línea. |

**Transacción.** Una ráfaga Wishbone lógica por línea. Sólo se presenta una
palabra sin terminar a la vez. El primer ↑ con `CYC && STB` ya puede recibir
`ACK`; sin `ACK/ERR` se mantiene dirección, `CTI` y todo el control. En un ↑
con `ACK` se escribe `DAT_R` y después se presenta la dirección siguiente.
`ACK` puede aparecer en flancos consecutivos. La aceptación de la palabra
179 publica la línea y baja `CYC/STB`. No se da crédito a un `ACK` fuera
del ciclo ni se cancela una palabra porque caiga `PIX_READY`.

`CTI` describe los beats Wishbone, no los pulsos de `CS#`. La versión fijada
puede encadenar lecturas adyacentes incluso sin `CTI=010`, y puede drenar
datos internamente después de un `ACK` sin entregarlos como otra lectura.
El modelo permite espera antes de cualquier beat y devuelve exactamente uno
por `ACK`; no emula `CS#` ni asegura que el controlador físico permita
mantener una línea completa bajo una sola selección. Como referencia,
180 palabras por comandos aislados, sólo contando los 9 ciclos `END`
entre comandos, gastarían `179×9/40 MHz = 40,275 µs`, ya por encima del
presupuesto de memoria de este diseño. No se presupone que lecturas separadas
rindan como una ráfaga.

## 3. Datapath y control, de abajo hacia arriba

1. **Dirección y captura (`↑sys`).** `FB_ADR[29:0]` nace en `FB_BASE>>2` y
   avanza con cada `ACK` válido; al finalizar la palabra 179 de la línea 359
   vuelve a base. `WR_IDX[7:0]` cuenta 0…179 y `LINE_IDX[8:0]` cuenta
   0…359. Los comparadores de fin separan palabra, línea y cuadro sin
   multiplicadores. El `ACK` habilita el puerto de escritura en `WR_IDX`.
2. **Búfer de línea con propiedad cruzada.** Una RAM 1W/1R de doble reloj,
   180×32 útiles (720 bytes; espacio de hasta 256×32 con direcciones de
   8 bits). `PUB_TGL` se alterna al escribir la última palabra. Tras dos
   FF en el receptor, `PUB_BYTE != FREE_TGL` autoriza leer (`HAVE_LINE`).
   `FREE_TGL` se alterna justo al aceptar el píxel 359; tras dos FF en
   `sys`, `PUB_TGL == FREE_SYS` autoriza reutilizar el búfer. Cada bit
   permanece estable hasta que la otra parte haya respondido. Los datos
   cruzan por la RAM, con el puerto lector habilitado sólo tras publicar la
   línea; no hay un bus de datos conectado a sincronizadores bit a bit.
3. **Desempaquetado (`CLK_BYTE`).** `RD_IDX[7:0]` y `HI` arrancan en 0.
   Leer en ↑ si `HAVE_LINE && (!RAM_Q_VALID || NEXT_WORD)`. `RAM_Q` es
   la salida registrada de la RAM: conserva dato si no se lee.
   `RAM_Q_VALID` se activa en ese ↑ de lectura y se borra en ↑ si no hay
   línea. `PIX_VALID = !RST_BYTE && HAVE_LINE && RAM_Q_VALID`. En ↓ con
   `PIX_VALID && PIX_READY`, `HI=0` pasa a 1; `HI=1` vuelve a 0 e
   incrementa `RD_IDX`, o vuelve a 0 y devuelve la línea en el último par.
   `NEXT_WORD` es un pulso registrado en ↓ al aceptar la mitad alta de
   un par no final; ordena la lectura del par siguiente en el ↑ intermedio.
   Así hay un píxel por ↓ cuando se admite, sin registro adicional de
   32 bits. Al estancar, no cambian ni mitad ni índice ni dato del píxel
   pendiente. Verificar el camino RAM/MUX → entrada de la fuente en
   medio ciclo (≈9,09 ns nominales); es un requisito, no STA realizada.
4. **Control de memoria.** FSM de `sys`: `ESPERA_BÚFER` (`WAIT_BUFFER`,
   inicial) → `LEE_LÍNEA` (`READ_LINE`) al igualarse los tokens. `LEE_LÍNEA`
   mantiene el ciclo; cada respuesta
   buena actualiza el datapath. El último `ACK` publica y devuelve la FSM a
   `ESPERA_BÚFER`. `ERR` lleva a `FALLO` (`FAULT`) hasta reset sin publicar la línea
   parcial. `CYC/STB` son salidas Moore enmascaradas por reset; la escritura,
   el avance y la publicación son enables Mealy, calificados por el estado y
   la respuesta. El lado byte sólo necesita posición y validez, sin FSM.

La RAM adicional permite que la memoria llene una línea aunque los dos bancos
existentes estén ocupados, y desacopla la entrega continua de los tiempos de
Wishbone. Un único espacio de línea basta para el presupuesto de abajo:
la escritura y la descarga del búfer se serializan; no se agregan otro
banco al lector ni almacenamiento de cuadro. Con `PIX_READY=0`, se pueden
recibir todos los beats ya comprometidos porque hay espacio reservado para
180 palabras. Después no se lanza la siguiente lectura hasta recibir la
devolución. El orden lo determinan el único `FB_ADR`, la propiedad exclusiva
del búfer y el avance por aceptación; los bancos de la fuente sirven sus dos
copias independientemente de que el lector se encuentre detenido.

### Reset y pérdida de reloj

En la primera verificación, un coordinador externo al lector combina las
peticiones activas altas `RST_SYS_REQ` y `RST_BYTE_REQ`. Ambas asertan la misma
época de reset en los dos dominios. La aserción alcanza las máscaras,
los tokens de origen y sus sincronizadores aun si se detiene un reloj;
cada reset local se libera con
dos ↑ de su reloj y permanece activo para que el estado síncrono observe
reset (incluido ↓ para el lector/fuente y ↑/↓ para el enlace). `RST_SYS`
también resetea el endpoint del **modelo**: éste elimina toda respuesta de
la época anterior. `RST_BYTE` se comparte con la fuente y el enlace, que
reinician bancos y encuadre. No se hace un reset unilateral de tokens.

En reset se anulan `CYC/STB`, escrituras, lecturas y `PIX_VALID`; vuelven a
cero los tokens y sus sincronizadores, contadores, fase y validez. La RAM
no se borra. Una respuesta en el mismo ↑ que reset no se escribe. Tras
liberarse `sys` puede llenar aun con byte en reset; el token publicado se
conserva hasta que byte vuelva y acepte la línea. Si se detiene un reloj
sin reset se conserva la propiedad y se pierde el plazo; al volver se
reanuda con los datos en orden, suponiendo que el endpoint también haya
conservado su transacción. No existe plazo de reset o de servicio en un
dominio sin reloj.

**Punto de revisión para integración física.** El frontend fijado no
garantiza cancelar una aceptación nativa al bajar `CYC`: puede responder
tarde. Para que una respuesta vieja no se confunda con la primera palabra
del nuevo cuadro, la integración deberá garantizar un reset de transacciones
coordinado o un drenaje con aislamiento antes de rearmar. Tampoco se puede
reiniciar sólo al lector y preservar el encuadre vigente: el puerto de
píxeles no tiene marca de cuadro. La fuente y el enlace deben reiniciar
juntos con el lector. Si la conexión futura atraviesa el interconector
compartido de LiteX, su `Timeout` por defecto puede sintetizar un `ACK`
con `DAT_R=0xFFFFFFFF` y registrar el error aparte; la conexión debe evitar
que se trate ese acuse como dato de vídeo. Quedan por revisar esas
conexiones, la reserva de `FB_BASE`, el tiempo máximo con `CS#` activo
del chip y el servicio/arbitraje real.

## 4. Presupuesto por línea y encuadre

**Límite de la fuente.** Con `READY && LOCK`, una activa comienza con LP01
en ↓0; el último consumo es ↓1135. Numerando ahora desde el ↓ que libera
el banco de la segunda copia de `n`, el banco acepta `n+2` en ↓1…2361.
Su último píxel debe entrar a más tardar en **↓2361 (42,927 µs)**;
la fuente precarga P0 en ↓2362 y el enlace arbitra en ↑2362,5
(42,955 µs). Hay 2361 flancos de escritura, 360 aceptaciones obligatorias,
y hasta **2001 flancos sin aceptar** (36,382 µs). Es el límite de la
fuente desde banco libre, independiente de la microarquitectura del lector.
La demanda media durante activas es `720 B / 42,40 µs = 16,98 MB/s`
(8,49 Mpíx/s). Un caudal medio suficiente no cubre una espera concentrada.

**Presupuesto del lector.** Sea `W` el número de ciclos `sys` entre el ↑
que activa `CYC/STB` y el ↑ del `ACK` 179, incluyendo espera inicial,
respuesta de cada beat y esperas intermedias. Los límites de diseño se
calculan para relojes nominales en marcha y sincronizadores de dos etapas
con fase arbitraria (sin aplazamiento extra por metastabilidad; dejar
margen al especificar un servicio físico).

| Tramo sin espera de `PIX_READY` | Cota |
|---|---:|
| P359 anterior → devolución sincronizada y activación de `CYC/STB` | `3 Tsys` |
| Ciclo Wishbone → `ACK` final, escritura y publicación | `W Tsys` |
| Publicación → dos ↑ de sincronización, lectura de P0 en el ↑ siguiente y primera aceptación en ↓ | `4 Tbyte` |
| Primera → última aceptación | `359 Tbyte` |
| Total `S` sin bloqueo del banco de destino | `(W+3)×25 ns + 6,600 µs` |

- **Servicio repetible:** `S ≤ 2332 Tbyte = 42,40 µs` exige
  **`W ≤ 1429 ciclos sys = 35,725 µs`**. Son como máximo 1249 ciclos
  extra sumados respecto a 180 `ACK` consecutivos desde la primera
  oportunidad. No es una cota independiente para cada palabra.
- **Demora aislada:** si el lector puede empezar desde la liberación del
  banco (incluyendo hasta `3 Tsys` para recuperar el búfer) y no arrastra
  retraso anterior, ese plazo de 42,927 µs permite `W ≤ 1450 ciclos sys`
  (36,250 µs) bajo la misma cota CDC. Una línea prefabricada gana margen;
  una devolución tardía lo reduce. El límite de fuente no se puede usar
  como periodo de servicio sostenido.
- **Backpressure y prueba de la cota.** Sea `Aₙ` el ↓ de última aceptación
  por la fuente y `Dₙ` su plazo. Con banco disponible, el fin teórico de
  `n` no supera `Aₙ₋₁ + S`. Si el banco está ocupado, el primer ↓ se desplaza
  hasta `Rₙ + Tbyte`, siendo `Rₙ` la liberación del banco para esa línea.
  La descarga tarda 360 flancos y la fuente no retira `READY` a mitad de
  su llenado; por tanto `Aₙ ≤ max(Aₙ₋₁ + S, Rₙ + 360 Tbyte)` (omitir
  el segundo término si el banco nunca estuvo ocupado). Para una activa
  continua, `Rₙ + 360 Tbyte ≤ Dₙ` y `Dₙ − Dₙ₋₁ = 2332 Tbyte`.
  Esto explica por qué un solo búfer CDC basta sin contar los intervalos
  con ambos bancos llenos como servicio disponible.

Las dos cotas redondean publicación → primera aceptación a `4 Tbyte`.
Afinando los flancos nominales, para terminar en ↓`d` hay que aceptar P0
en ↓`(d−359)` y publicar estrictamente antes de ↑`(d−361,5)` (el primero
de los dos ↑ del sincronizador). Desde un ↓ de origen, exigir
`(W+3) Tsys < (d−361,5) Tbyte` permite un ciclo `sys` más: 1430 para
`d=2332`, y 1451 para `d=2361`. El diseño usa las cotas conservadoras de
arriba; la diferencia no es un margen físico validado.

**Arranque.** Se pide la línea 0 al liberarse `sys`, aun con `INIT_DONE=0`.
Para no agregar espera tras la inicialización, P359 debe entrar en el
penúltimo ↓ antes del primer ↑ elegible en `LINE_WAIT`, y P0 debe quedar
precargado en el último ↓. El arbitraje precede los 27 ciclos de `CLK_PRE`
del primer LP01, por lo que esos ciclos no cuentan para entregar la línea 0.
Con los dos dominios disponibles y banco vacío, desde la activación de
`CYC` se reservan `W Tsys + 363 Tbyte` hasta P359, además de la precarga.
Si no alcanza, el primer arbitraje espera. La línea 1 puede llenar el
segundo banco durante las ocho cortas iniciales.

**Cruce de cuadro.** Tras la segunda copia de 358 se libera el banco que
recibirá la línea 0 siguiente mientras se sirven las dos copias de 359.
Su plazo es el de la **primera corta** posterior a 359: 2361 ciclos desde
la liberación tras 358, a la misma separación de 2332 ciclos respecto al
plazo de 359. Esperar a que termine 359 dejaría sólo 29 flancos de
escritura. Ya ofrecida la línea 0, las 15 cortas finales y las 8 iniciales
no consumen píxeles, y la línea 1 del cuadro nuevo puede llenar el banco
liberado tras 359. Entre los plazos de la nueva línea 0 y la nueva línea 1
hay **25 periodos físicos**: la primera copia activa de la línea lógica
0 comienza 23 periodos después de la primera corta; la de la lógica 1,
25. En el arranque, la primera copia de la lógica 1 llega diez periodos
físicos después del primer LP01; entre los arbitrajes iniciales se suman
además los 27 ciclos de `CLK_PRE`. Las siguientes líneas vuelven al plazo
activo.

**Incumplimiento.** Si falta una línea completa y precargada en el
arbitraje, `VID_REQ` y `VID_LINE_RDY` quedan bajos y `LINK_FSM` espera en
`LINE_WAIT`. Se extiende el intervalo hasta que los datos lleguen;
`FRAME_TIMING` no adelanta el descriptor. Esto aplica a activas y cortas.
Un payload admitido no se corta ni se rellena; al terminar las líneas ya
disponibles, una memoria sin respuesta deja el enlace esperando
indefinidamente. No se implementa timeout por plazo ni se afirma que el
panel tolere la extensión.

## 5. Verificación con el modelo

| Caso | Estímulo y criterio |
|---|---|
| Orden y extremos | Patrón no simétrico entre bytes, mitades, palabras y líneas. Scoreboard verifica 64 800 direcciones, `CTI/BTE`, los 129 600 píxeles aceptados y la vuelta a P0. Bordes dirigidos `x=0,1,358,359`, `y=0,1,358,359`; sin leer relleno ni fuera de rango. |
| Ráfaga y esperas | `ACK` consecutivos; esperas en primer, intermedio y último beat, con fases sys/byte variadas. Dirección y `CTI` estables sin `ACK`; uno y sólo un write por `ACK`, publicación sólo con el último. `ERR` con y sin `ACK`: línea parcial nunca visible, reinicio por reset. |
| Backpressure | Bajar `PIX_READY` con la mitad baja y con la alta ofrecidas, en P359, y antes/durante una lectura pendiente. Retener dato hasta aceptar; probar ambos bancos llenos, una tercera línea publicada y ninguna cuarta solicitud hasta devolverla. |
| Reset | Pedir desde sys y desde byte en ensayos separados, incluidos `ACK` simultáneo, respuesta pendiente que el modelo debe cancelar, línea publicada y mitad alta retenida. Variar orden de liberación de los relojes. Verificar que no sobrevivan tokens, respuestas ni líneas de la época anterior; primer acceso en base y primer píxel de línea 0 tras realinear fuente/enlace. |
| Límite activo | Integrar con fuente/enlace vigentes. Controlar espera y fase para que P359 caiga en ↓2361 y luego en ↓2362. Sólo en el segundo caso pierde el arbitraje nominal. Verificar payload de 1080 palabras sin burbujas, copia vertical y continuidad de descriptores. Ensayar también `W=1429` repetido en régimen nominal. |
| Encuadre y demora | Retardar línea 0 antes de la primera admisión de arranque y antes de la primera corta tras la última activa. Comparar con línea a tiempo, contando las 23 cortas sin `VID_RD` en régimen, y con memoria bloqueada hasta agotar ambos bancos. Reanudar sin saltos ni repetición de línea vieja. |

### Resultados

- [Banco del lector](../sim/integration/ppu_framebuffer_reader/ppu_framebuffer_reader_TB.v):
  comprobó las 64 800 palabras y los 129 600 píxeles de un cuadro, más la
  vuelta a P0/P1. Ejercitó esperas, mitades y P359 retenidos, `ERR` con
  y sin `ACK`, reset durante una lectura pendiente y liberaciones en
  distinto orden con un reloj detenido.
- [Banco con fuente y enlace](../sim/integration/ppu_framebuffer_reader/ppu_framebuffer_video_TB.v):
  comprobó un cuadro activo completo, 356 líneas consecutivas a 1429 ciclos
  `sys` por línea, y las 23 cortas entre cuadros sin `VID_RD`. En ↓2361 se
  mantuvo la cadencia; al terminar en ↓2362, la siguiente ráfaga se retrasó
  un ciclo. También verificó espera antes del primer VSS, espera antes de
  la primera corta tras la última activa, retención de la tercera línea
  con ambos bancos ocupados y reinicio del encuadre. Con `+wrap_on_time`,
  la siguiente línea 0 recibió el mismo servicio de 1429 ciclos y se
  admitió la primera corta a tiempo.
- Yosys mapeó la RAM del lector a una BSRAM `SDPX9B`. Una prueba de
  enrutado aislada, con lector, coordinador y fuente, cumplió 40/55 MHz en
  los caminos reportados por nextpnr. El informe detallado no incluye la
  salida de esa BSRAM, por lo que el camino de medio ciclo RAM/MUX →
  fuente sigue sin certificarse. No se midió la PSRAM ni el panel.

La regresión se ejecuta con `pixi run make BUILD=build/framebuffer-regression test`.
Para comprobar el cruce sin demora adicional:
`pixi run vvp -N build/framebuffer-regression/sim/ppu_framebuffer_video.vvp +wrap_on_time`.
Para generar ondas, usar `pixi run make sim MODULE=ppu_framebuffer_reader`
o `pixi run make sim MODULE=ppu_framebuffer_video`.
