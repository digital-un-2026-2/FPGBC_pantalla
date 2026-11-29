# Targets FPGBC con LiteX/Migen

El [target `fpgbc_white`](fpgbc_white.md) integra la inicialización LP
y el vídeo HS RGB888. Los perfiles y los comandos de simulación y bitstream
están en el [README de la raíz](../../README.md).

Ensayos locales sin CLK periódico externo:
[DATA_ONLY](../../gateware/docs/ensayo_data_only.md) y su revisión temporal
[DATA_TIMING](../../gateware/docs/diseno_data_timed.md). Son variantes experimentales:
en `DATA_ONLY`, CLK P/N queda en `11` durante init y `00` durante vídeo,
con su rama HS aislada. Las pruebas offline no equivalen a imagen validada
en el LCD.

## Pruebas y auditoría

Desde la raíz:

```sh
pixi run --locked test-gateware  # pruebas Python de E/S, fusibles y empaquetado
make test                       # simulación del enlace con modelos Gowin
make audit                      # pines, aislamiento, rutas y fusibles
make bitstream                  # empaqueta y verifica la relectura
```

El empaquetado pasa por la auditoría del top. Consultar el [mapa de E/S y
los datos físicos](../hardware.md) y, para los resultados medidos de
la iteración LP, la [comparación de capturas](../experiments/comparacion_LP_ITERATION_2.md).
