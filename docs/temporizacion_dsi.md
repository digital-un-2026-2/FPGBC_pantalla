# Temporización y protocolo MIPI DSI

[Inicio](../README.md) · [Arquitectura](arquitectura.md) · [Hardware](hardware.md)

## Configuración nominal

| Magnitud | Valor y procedencia |
|---|---|
| `CLK_REF` | 40 MHz, referencia de la placa declarada en el target |
| `CLK_HS` | 220 MHz configurados por `rPLL`: 40 MHz ÷ 2 × 11 |
| `CLK_BYTE` | 55 MHz configurados por `CLKOUTD` (÷4); 18,182 ns/ciclo nominales |
| Tasa HS | 440 Mbit/s por carril, calculados por DDR a 220 MHz; 880 Mbit/s agregados |
| Geometría y periodo | 720 × 720 RGB888, `C_LINE=1166` ciclos por línea y 743 líneas por cuadro en RTL |
| Línea y cuadro | 21,20 µs y 15,7516 ms, calculados a partir de `CLK_BYTE`; refresco nominal ≈63,49 Hz |
| Reloj reenviado | Continuo durante vídeo, incluso entre ráfagas; `IODELAY` de 32 taps configurados |

El número de taps es un ajuste de la implementación. La fase y el retardo
resultantes en el conector requieren medición.

## Del prearranque al vídeo

```text
Rearme → LP11 conducido → evento LP01 en los tres pares → guarda en LP11
  → pin 26 alto → recuperación → preámbulo en D0 → LP11 → cesión a LP_TX
  → 18 paquetes DSI en LPDT → última espera (arranca CLK HS) → INIT_DONE
  → primera entrada HS de datos → ráfagas por línea con CLK continuo
```

Los estados de par se escriben P,N. Desde `LP_DRIVEN`, `panel_startup`
espera unos 281,358 ms; después aplica `01` a los tres pares durante
421 ciclos de byte (≈7,65 µs) y vuelve a `11` durante unos 369 µs antes
de solicitar el pulso. `PANEL_CTRL` permanece alto 8000 ciclos de
`CLK_REF` (200 µs nominales), seguido por 8012 ciclos de recuperación
(200,30 µs) antes del cruce a byte. D0 pasa por
`11 → 10 → 00 → 01 → 00 → 10 → 11`, con duraciones intermedias de
6/5/6/33/6 ciclos. Tras otros 100 ms en LP11 el PHY devuelve la
selección de símbolos LP a `mipi_tx` y el top concede la inicialización.
Son duraciones de RTL; los cruces entre dominios añaden latencia.

## Inicialización LPDT

La [ROM](../rtl/init_sequencer/init_mem.hex) conserva 204 bytes DSI
distribuidos en 18 paquetes. Hay 15 pausas de 9 ms, dos de 65 ms
(después de los paquetes 5 y 10) y una final de 7 ms. Se conservan las
cabeceras y checksums capturados: `DT=0x29` es Generic Long Write,
`0x09` es Null Packet y `0x05` es DCS Short Write sin parámetro.
Sleep Out (`0x11`) y Display On (`0x29`) son opcodes de `DT=0x05`;
los bytes Data1 capturados (`0x45`, `0x03`) se mantienen en la cabecera.

En D0, `lp_tx` entra en Escape con `11 → 10 → 00 → 01 → 00`, transmite
`0x87` y el paquete LSB primero, y sale con `10 → 11`. Cada bit usa
una marca (`10` para 1, `01` para 0) seguida de `00`. `LP_DIV=6` fija
109,09 ns nominales por símbolo y ≈4,58 Mbit/s en el flujo de datos LP.
D1 y CLK permanecen en LP11 durante los paquetes. `PREPARE_CLK` inicia
la entrada del reloj a HS al comienzo del último milisegundo de la
espera final; sólo después de `END` se ofrece vídeo.

## Cuadro y ráfaga HS

| Líneas del cuadro (base cero) | Paquetes tras SoT | Palabras tras SoT |
|---|---|---:|
| 0 | VSS → HSE → EoTp | 6 |
| 1–7, 728–742 | HSS → HSE → EoTp | 6 |
| 8–727 | HSS → Blanking → RGB888 → EoTp | 1124 |

Los paquetes cortos VSS (`0x01`), HSS (`0x21`), HSE (`0x31`) y EoTp
(`0x08`) ocupan dos palabras cada uno. En la línea activa, HSS y el
Blanking (`0x19`, 68 bytes cero y CRC fijo) forman el prefijo de 39
palabras. El paquete RGB888 (`0x3E`) añade 1083 palabras: dos de cabecera
con ECC, 1080 de píxeles (2160 bytes) y una de CRC. Luego siguen dos
palabras de EoTp. Los bytes se reconstruyen D0 antes de D1.

El periodo se cuenta de LP01 a LP01. La FSM lógica dedica 4 ciclos a
LP01, 3 a preparación LP00, 7 a cero HS y 1 a SoT. Antes del LP01 de la
primera ráfaga, `CLK_PRE` ocupa 27 ciclos fuera del periodo de línea.
El PHY aplica sus propias ventanas de polarización, habilitación y
liberación de drivers. En ↓ consecutivos:

| Flanco de `CLK_BYTE` | `PHY_IF` registra | El serializador captura |
|---|---|---|
| ↓−1 | SoT `B8/B8` | Aún en cero HS |
| ↓0 (`PK_START`) | Primera palabra del prefijo | SoT anterior |
| ↓1 … ↓N−1 | Resto, hasta la segunda palabra de EoTp | Palabra del ↓ anterior |
| ↓N, con `HS_REQ=0` | Sin datos HS | Última palabra de EoTp |
| Desde ↓N+1 | Sin datos HS | Trail por carril, complemento del último bit |

`N` es el número de palabras tras SoT. `EOT` reserva un ciclo de drenaje
y cuatro de trail lógico; el PHY añade margen a la habilitación física
para el pipeline de `OSER8` antes de volver a LP11. Con el enlace
disponible, `LP11` y el ciclo de arbitraje completan los 1166 ciclos;
la ráfaga corta añade 1118 ciclos de reposo respecto a la activa.

## Evidencia de captura

Estas referencias corresponden a señales digitalizadas del equipo
original. Los tiempos son relativos a flancos, no a la alimentación.

| Captura | Observación que informa el diseño |
|---|---|
| `MIPI_DSI.kvdat` (50 MS/s, seis conductores) | Evento `01` en los tres pares, con transitorios al inicio y ventana de 7,66 µs en CLK_P. Secuencia corta de D0 de ≈1,00 µs y ≈100 ms hasta el primer LPDT. Tras el último LPDT, primera actividad de CLK ≈6 ms después y de datos ≈7 ms después. |
| `LP_MIPI_DSI.kvdat` y `LP_MIPI_DSI_NEW.kvdat` (100 MS/s, par D0 completo) | Ambas muestran el preámbulo corto de D0. En los comandos, marca + espacio ordinarios ≈200 ns. En el primer paquete se midieron ≈510–520 ns de LP00 antes de `87`, ≈180–190 ns para la última marca y ≈310–320 ns de LP00 tras ella. El divisor fijo del RTL aproxima los símbolos ordinarios; no reproduce esos alargamientos. |
| `PIN_26.kvdat` (100 MS/s, pin 26 y dos conductores DSI) | ≈281,358 ms desde la subida inicial de D0_N hasta el evento previo; 368,75 µs desde el fin del evento en el otro canal hasta el pulso de 200 µs; 200,30 µs desde el fin del pulso hasta actividad en D0_N y ≈100 ms desde el fin del preámbulo hasta LPDT. Flancos repetidos separados 21,20 µs en la actividad posterior respaldan el periodo de línea, sin decodificar el contenido HS. |

La decodificación de `LP_MIPI_DSI.kvdat` comprobó los 18 ECC y los 16
CRC aplicables. Las pausas observadas entre comandos fueron ≈8,9998 ms
y ≈64,9997 ms, redondeadas en ROM a 9 y 65 ms.

| Adquisición | SHA-256 |
|---|---|
| `LP_MIPI_DSI.kvdat` | `aeab1015857e9e58ebfc47017390ecb5971a0ecf97eae83107e868e28f0d8292` |
| `LP_MIPI_DSI_NEW.kvdat` | `581cad47a1290d067f70596519ee13cbc02aea7ae51d02bbd0c9f5bc410d6338` |
| `MIPI_DSI.kvdat` | `3dd920ef4d1f3bb6493952bc9a1b774746324546bcde99afbfb3ef0877a7e855` |
| `PIN_26.kvdat` | `71b4f25a92a647dd24c4e2bd2200b46fc9f1c2cc3c10f65aa205cba8aae5fa22` |

Falta una adquisición simultánea de los seis conductores y del pin 26
para comprobar el prearranque completo. La tabla de ráfagas describe
el RTL funcional, no una decodificación del vídeo original.
