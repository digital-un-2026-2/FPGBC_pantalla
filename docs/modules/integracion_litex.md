# Targets FPGBC con LiteX/Migen

El [target `fpgbc`](../../gateware/targets/fpgbc.py) integra la inicialización LP
y el vídeo HS RGB888. Los comandos de simulación y bitstream
están en el [README de la raíz](../../README.md).

## Pruebas y auditoría

Desde la raíz:

```sh
make test   # simulación del enlace y pruebas Python de auditoría
make build  # pines, aislamiento, rutas, fusibles y relectura del bitstream
```

El empaquetado pasa por la auditoría del top. Consultar el [mapa de E/S y
los datos físicos](../hardware.md) y, para los resultados medidos de
la iteración LP, la [comparación de capturas](../experiments/comparacion_LP_ITERATION_2.md).
