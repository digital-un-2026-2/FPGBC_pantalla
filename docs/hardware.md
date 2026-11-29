# Hardware y conexiones eléctricas

[Inicio](../README.md) · [Arquitectura](arquitectura.md)

La placa FunnyPlaying FPGBC usa la Gowin GW2AR-LV18EQ144PC8/I7,
encapsulado EQ144P, y un LCD de 720 × 720 identificado como familia
LCD-49754. El modelo exacto y el controlador del panel siguen sin confirmar.

## Pinout

Los números son pines de la FPGA. La
[plataforma LiteX](../gateware/platforms/fpgbc.py) declara los estándares
de E/S; las tensiones medidas se indican por separado.

| Par | LP P/N | HS P/N |
|---|---|---|
| D0 | 122 / 123 | 117 / 116 |
| D1 | 124 / 125 | 115 / 114 |
| CLK | 126 / 128 | 113 / 112 |

Cada conductor tiene dos ramas: un `TBUF` de BANK0 en serie con 100 Ω y
un `TLVDS_TBUF` de BANK1 diferencial por par, conectado directamente.
Las seis resistencias de rama no son una terminación entre P y N.

```text
Pad LP ── 100 Ω ──┬── conductor del panel
Pad HS ───────────┘
```

| Ramas | VCCIO / medición con multímetro | Configuración de E/S |
|---|---|---|
| LP (BANK0) | Pin 127 / 1,21 V | `LVCMOS12`, DRIVE=8, slew FAST, sin pull |
| HS (BANK1) | Pin 109 / 2,52 V | `LVDS25` diferencial, sin pull |

En LP se deshabilita la rama diferencial. En HS se polariza a cero por
las ramas LP de 100 Ω mientras conduce el diferencial. Los pulls
declarados aplican tras la configuración; el RTL no controla el
estado previo de los pads. Las tensiones de banco no establecen por sí
solas la amplitud común o diferencial en el conector.

| Recurso | Pin | Configuración y función en el diseño |
|---|---:|---|
| Referencia | 11 | `LVCMOS33`, 40 MHz |
| Pulsador | 120 | `LVCMOS25`, pull-up; activo bajo, reset de la lógica de placa |
| `PANEL_CTRL` | 26 | `LVCMOS33`, DRIVE=8, slew SLOW, pull-up; pulso alto en el prearranque |
| Backlight EN | 46 | `LVCMOS33` sin pull; alto durante funcionamiento |
| Backlight PWM | 47 | `LVCMOS33` sin pull; bajo sostenido para brillo máximo, alto en reposo |

La función del pin 26 en el LCD, su continuidad hasta el panel y las
amplitudes en esa ruta no están confirmadas. El perfil declarado del
pin 26 y los de backlight no son mediciones de VCCIO de BANK6 y BANK5.
Ver barras con brillo máximo confirma el funcionamiento de la combinación
EN/PWM en la placa probada; queda por caracterizar el circuito de backlight.

## Programador

El objetivo de carga usa un FT232RL con `--pins TXD:CTS:RTS:RXD` en el
orden TDI:TDO:TCK:TMS de openFPGALoader, a 1 MHz. Comprueba la
asignación y la referencia de tierra del cable antes de conectarlo.
Mantén el panel conectado antes de alimentar la placa.

## Alcance de la comprobación eléctrica

Quedan por medir niveles y transitorios LP, amplitud y modo común HS,
y fase/ojos de CLK, D0 y D1 en el conector. El LA1010 registra niveles
respecto de un umbral, no amplitudes ni calidad de señal HS a 440 Mbit/s.
Las barras visibles, los modelos de pads y el enrutado digital no
constituyen una prueba de conformidad MIPI D-PHY.

Referencias: [Gowin UG229](https://cdn.gowinsemi.com.cn/UG229E.pdf)
(encapsulado), [DS226](https://cdn.gowinsemi.com.cn/DS226E.pdf) (límites
eléctricos), [UG289](https://cdn.gowinsemi.com.cn/UG289E.pdf) (primitivas
y E/S) y [TN100](https://cdn.gowinsemi.com.cn/TN100.pdf) (red LP/HS).
