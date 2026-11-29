# Pantalla FPGBC

Controlador MIPI DSI para la Gowin GW2AR-LV18EQ144PC8/I7. La configuración
validada en placa muestra barras RGB888 de 720 × 720 con brillo máximo,
dos carriles HS y reloj diferencial reenviado.
El enlace usa 1166 ciclos de byte por línea y 743 líneas por cuadro.
`PANEL_STARTUP` conduce el preámbulo LP y el pulso de 200 µs del pin 26
antes de entregar el enlace a la inicialización de 18 paquetes.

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

`frame_timing` comprueba el encuadre completo. El banco `mipi_tx`
reconstruye el tráfico del TOP desde los pads modelados; con `+full_frames`
comprueba dos cuadros completos. `make build` audita el reloj reenviado
con IODELAY de 32 taps y las rutas de los carriles HS. Las recetas de los
ensayos anteriores están en `d8567ca`.

[Documentación](docs/README.md) · [Datos físicos y pinout](docs/hardware.md)
