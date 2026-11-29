# Pantalla FPGBC

Objetivo: mostrar barras RGB888 por MIPI DSI con dos carriles HS y reloj
diferencial reenviado. El diseño usa `init_sequencer → mipi_tx → phy`;
LiteX conecta esos bloques a los pines de la FPGA.

```sh
make test       # prueba rápida del enlace, sin GUI
make sim        # genera build/panel/fpgbc_white.fst
make wave       # abre esas ondas en GTKWave
make bitstream  # sintetiza, enruta y audita build/panel/fpgbc_white.fs
```

Hace falta [Pixi](https://pixi.sh/); `make` usa el entorno fijado en `pixi.lock`.
La prueba corta las pausas DCS solo en el simulador. El bitstream se genera sin
conectar ni programar la placa.

## Qué emite y qué falta

- **LP:** D0 envía 11 comandos DCS del [driver LT031MDZ4000][driver]:
  reset por software, configuración del panel, `Sleep Out` y `Display On`.
  La [tabla de comandos][tabla] define las pausas, incluidas las de 120 ms
  tras `Sleep Out` y `Display On`. Los 18 paquetes capturados también se
  pueden usar con el mismo modo de vídeo y PHY para la comparación A/B.
- **Vídeo:** ocho barras generadas localmente, 720 × 720 RGB888 en 750
  líneas a 60,01 Hz. Se envían por DSI con eventos de sincronismo (un VSS por
  cuadro, HSS en las demás líneas y HSE en blanking vertical). Cada línea
  activa lleva blanking, un paquete RGB888 de 2160 bytes con CRC y EoTp.
  A 440 Mbit/s por carril se alarga el porch delantero para mantener la
  cadencia y permitir la vuelta a LP entre líneas. Se usa el modo de 750
  líneas del driver enlazado; [la otra revisión][otro] usa 753.
- **PHY:** el diseño usa LP de 1,2 V nominales y drivers diferenciales HS en
  D0, D1 y CLK (440 Mbit/s por carril, reloj de 220 MHz). El retardo del
  reloj desplaza el flanco de muestreo dentro del bit en el modelo.
  Falta confirmar la variante exacta del LCD y medir niveles, terminación y
  fase en el nodo del panel. Aún no hay imagen verificada.

## Simular el arranque del panel

```sh
make -j2 test VARIANT=panel-startup        # banco a escala real y TOP solo LP
make test VARIANT=panel-startup-video      # comprueba el rearme desde vídeo HS
make sim VARIANT=panel-startup             # ondas del TOP solo LP
```

`PANEL_STARTUP` idealiza el evento LP previo en los tres pares, genera un
pulso interno de 200 µs y reproduce el preámbulo de D0 antes de habilitar
los 18 paquetes de la captura. Los bancos del TOP abrevian las dos
esperas largas de prearranque; el banco aislado prueba los tiempos reales.
En esas variantes de simulación `PANEL_CTRL` queda interno. Las variantes
siguientes lo conectan al pin 26 como pulso de arranque activo alto:

```sh
make -j2 test bitstream VARIANT=panel-pin26-white
make -j2 test bitstream VARIANT=panel-pin26-bars
```

Ambas usan la ROM capturada y el vídeo/PHY de `panel-capture-743`. El
pin 26 es `OBUF/LVCMOS33`, BANK6, `DRIVE=8`, `SLEW_RATE=SLOW`,
`PULL_MODE=UP`, según el perfil de fusibles recuperado del original.
El destino en placa y su función en el LCD siguen sin confirmar.

Las variantes `panel-pin26-white-blmax` y `panel-pin26-bars-blmax` conservan
el pin 26 y ensayan brillo máximo con 46/47 en `1/0` tras INIT y `0/1` en
reposo o fallo. El nivel bajo sostenido se deduce de la lógica del original;
el brillo máximo debe confirmarse en placa.

## Comparación A/B de la inicialización LP

```sh
make -j2 test bitstream                      # A: build/panel/fpgbc_white.fs
make -j2 test bitstream VARIANT=panel-capture # B: build/panel-capture/fpgbc_white.fs
make -j2 test bitstream VARIANT=panel-capture-clk # C: build/panel-capture-clk/fpgbc_white.fs
make -j2 test bitstream VARIANT=panel-capture-2120 # D: build/panel-capture-2120/fpgbc_white.fs
make -j2 test bitstream VARIANT=panel-capture-early-clk # E: build/panel-capture-early-clk/fpgbc_white.fs
make -j2 test bitstream VARIANT=panel-capture-743 # F: build/panel-capture-743/fpgbc_white.fs
```

A usa los 11 comandos del driver; B usa los 18 paquetes y las pausas de la
captura. Ambos conservan las barras, el reloj diferencial con el mismo
retardo, la cadencia de vídeo y los pines. Para comparar en placa, partir de
un arranque en frío con cada imagen y registrar si aparecen barras. El
backlight por sí solo no indica que el panel haya aceptado los comandos.

C conserva la receta de B y los 22,22 µs por línea. CLK sigue en LP durante
la inicialización; desde el inicio de vídeo oscila entre líneas y durante
el blanking hasta reset o aislamiento. D0 y D1 siguen entrando y saliendo
de HS por línea. Comparar B con C para aislar el efecto de sostener CLK.

D conserva la ROM, el reloj y los paquetes de C. Prepara CLK solo al iniciar
el vídeo y separa las líneas por 1166 ciclos (21,20 µs). En los pads
simulados, D0 queda en LP11 durante 309 ns entre líneas activas. Conserva
las 750 líneas por cuadro; el periodo de línea coincide con la captura,
pero el reposo de 220–230 ns y las 743 líneas observadas aún difieren.

E arranca CLK durante el último milisegundo de la pausa LP final de D.
Conserva los 7 ms de espera en D0/D1, la ROM y el encuadre. En el modelo
hay ~1 ms de reloj HS antes de la primera caída de D0_N de vídeo. Comparar
D con E para probar el adelanto observado en CLK, cuya duración en HS
todavía no está confirmada en el firmware funcional.

F reduce solo el porch delantero vertical de E, de 22 a 15 líneas. Así
mantiene las 720 líneas RGB, deja 23 de blanking y completa el cuadro en
15,7516 ms (743 × 21,20 µs). Las capturas no identifican qué paquetes
verticales envía el original; F conserva los de E para las líneas restantes.

### Ensayo de fase de CLK

Con F (32 taps) como referencia, estas dos imágenes cambian solo los taps
del IODELAY de salida de CLK. La simulación comprueba CRC y guarda de fase;
los taps no son una calibración del retardo físico en el LCD.

```sh
make -j2 test bitstream VARIANT=panel-capture-743-tap24
make -j2 test bitstream VARIANT=panel-capture-743-tap56
```

Cada bitstream queda en `build/<VARIANT>/fpgbc_white.fs`. Comparar desde
arranque en frío con el mismo panel.

### Toma de vídeo en caliente

```sh
make -j2 test bitstream VARIANT=panel-warm-video
```

`build/panel-warm-video/fpgbc_white.fs` usa el vídeo y PHY de F (743 líneas,
21,20 µs por línea, CLK de 220 MHz y 32 taps) sin enviar comandos LPDT.
Cuando el PHY está listo, espera 7 ms; durante el último ms ya oscila CLK,
con D0/D1 en LP11 hasta que arranca el vídeo.

Dejar el flex conectado y esperar a que el firmware original muestre
imagen. Cargar esta variante en SRAM manteniendo alimentada la placa.
Si aparecen barras, el vídeo funciona con el LCD ya configurado. Si no
aparecen, la interrupción del enlace al reconfigurar sigue siendo una
posible causa.

### Reloj reenviado con OSER8

```sh
make -j2 test bitstream VARIANT=panel-capture-743-oser8
```

`build/panel-capture-743-oser8/fpgbc_white.fs` conserva la ROM y el vídeo de
F. Los datos siguen usando `CLKOUT`; CLK usa un OSER8 con patrón alternante
y `CLKOUTP`, sin IODELAY. La fase y el ciclo útil se fijan a partir de los
fusibles del PLL original (`PHASE=7`, `DUTY=12`). La guarda de fase de este
banco es de 0,25 ns por lado en el modelo; no mide el ojo físico.

Esta variante conserva el aislamiento combinacional de las salidas con
`ISO`. En una sonda offline, conectar `Q1` a `OEN` no seleccionó el
`TRI_MUX=TMDDR` del original con nuestro empaquetador. El modelo del
fabricante también lleva `Q1` a cero en reset, lo que activaría un `OEN`
directo activo en bajo. Por ello la sonda no se empaqueta para probarla
en placa.

[Datos físicos y pinout](docs/hardware.md) · [Reglas de RTL](docs/reglas_diseno_rtl.md)

[driver]: https://github.com/will-tm/RPI-LCD-LT031MDZ4000/blob/fa7f622275c11bffb6bdf3946ec9987918a52d47/panel-jdi-lt031mdz4000.c
[otro]: https://github.com/jamwu/RPI-LCD-LT031MDZ4000/blob/22798c7a7ee714f0a17a0979ab6f09c7c86d3313/panel-jdi-lt031mdz4000.c
[tabla]: init_sequencer/tools/gen_init_mem_table.py
