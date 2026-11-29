# Pantalla FPGBC

Controlador MIPI DSI para la Gowin GW2AR-LV18EQ144PC8/I7. La configuración
validada en placa muestra barras RGB888 de 720 × 720 con brillo máximo,
dos carriles HS y reloj diferencial reenviado.

## Construir y cargar

```sh
pixi install --locked
pixi shell
make build
make configure-gowin
```

`make` equivale a `make build`. Genera `build/fpgbc.fs` tras verificar la
implementación. `make configure-gowin` actualiza el bitstream si hace falta
y lo carga en SRAM mediante openFPGALoader y el programador FT232RL.
La carga es temporal y no escribe la memoria flash.

## Simular

```sh
make test
make sim MODULE=lp_tx
make wave MODULE=lp_tx
```

`make test` ejecuta la regresión sin interfaz gráfica: arranque, paquetes y
CRC/ECC, vídeo y temporización, aislamiento, rearme y pruebas de auditoría.
El banco integrado acorta esperas de inicialización; el banco de arranque
comprueba las esperas de prearranque a escala real.

`make sim` ejecuta el banco indicado y guarda un `.fst` en `build/sim/`.
`make wave` abre ese archivo con GTKWave. `make help` lista los bancos
disponibles y `make clean` elimina los productos de este flujo.

El banco PHY histórico prueba un enlace sin el TOP de placa. La simulación
extendida (`+full_frames`) queda pendiente para cuadros completos desde los
pads. La sonda aislada de `CLOCK_GEN` queda pendiente por una discrepancia
de interfaz. La regresión habitual conserva la prueba del TOP en los
pads, la del encuadre completo en `frame_timing`, la simulación unitaria de
`CLOCK_GEN` y la auditoría de reloj del bitstream.
Los bancos, las sondas y el historial de los ensayos se conservan; las
recetas anteriores están en `d8567ca`.

[Documentación](docs/README.md) · [Datos físicos y pinout](docs/hardware.md)
