# Plataforma FPGBC

[Gateware](../README.md) · [Hardware y seguridad](../../docs/hardware.md)

`fpgbc.py` describe **dónde** se implementa el circuito: FPGA Gowin
`GW2AR-LV18EQ144PC8/I7`, reloj de 40 MHz, botón de reset y doce pads DSI.
Se usa la cadena
de herramientas abierta Apycula (`apicula` en la API de LiteX).

| Recurso | Pin de FPGA | Configuración del target |
|---|---|---|
| `clk40` | 11 | Entrada de reloj, periodo 25 ns |
| `global_rst_n` | 120 | Reset global activo bajo, LVCMOS25 con pull-up |
| `LP_{D0,D1,CLK}_{P,N}` | 122/124/126 y 123/125/128 | TBUF, LVCMOS12, sin pulls |
| `HS_{D0,D1,CLK}_{P,N}` | 117/115/113 y 116/114/112 | TLVDS_TBUF, LVDS25, sin pulls |

La referencia y el pinout están confirmados por el responsable.
`LVCMOS33` no se aplica a las líneas DSI.
El mapa eléctrico completo y sus precauciones viven en `docs/hardware.md`.

La instancia `gateware.targets.fpgbc_white`. El recurso UART se conserva
como referencia en el platform, pero este target no lo solicita ni lo utiliza.
Revisar el tratamiento de los doce pines DSI y los no utilizados antes
de implementar o programar un diseño.
