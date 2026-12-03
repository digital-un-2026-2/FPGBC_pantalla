# API gráfica FPGBC (`video_scene`)

[Inicio](../README.md) · [Arquitectura](arquitectura.md) · [Desarrollo y simulación](desarrollo.md)

Guía de uso e integración del subsistema de pantalla para el equipo de desarrollo del juego.

El motor gráfico en hardware (`video_source` + `VideoSceneMIPIDSIPHY`) dibuja la pantalla completa a **~63 Hz** de forma automática. El firmware del juego **no dibuja píxeles** ni tiene que refrescar el LCD: solo envía comandos ligeros para mover/mostrar/ocultar sprites, escribir texto en el HUD y publicar cambios con `gfx_commit()`.

---

## 1. Flujo completo en `FPGBC_digital_UN`

En el repositorio principal del proyecto ([`FPGBC_digital_UN`](https://github.com/digital-un-2026-2/FPGBC_digital_UN)), este repositorio está integrado como submódulo en `soc/FPGBC_pantalla/` y ya está cableado en `soc/FPGBC_unal_target.py` mediante `--video scene`.

### Paso 1: Activar el entorno Pixi

Desde la raíz de `FPGBC_digital_UN`:

```sh
git submodule update --init --recursive
pixi install
pixi shell
```

(Si aún no has compilado `nextpnr` ni descargado el toolchain RISC-V, ejecuta primero `pixi run setup-env`.)

### Paso 2: Sintetizar y cargar el SoC con pantalla (`--video scene`)

`soc/FPGBC_unal_target.py` construye el SoC LiteX (`femtorv` variante `intermissum`, botones de juego, UART por GB Link, `lib_unal` y `self.video_scene = VideoSceneMIPIDSIPHY(...)`):

```sh
python3 soc/FPGBC_unal_target.py --video scene --build --load
```

- Por defecto usa **16 KiB de RAM integrada** (`--integrated-main-ram-size 0x4000`), lo cual funciona directamente con `--video scene` porque el motor de escena lee fondo, sprites y fuente desde ROMs internas y **no requiere PSRAM**.
- Si el juego necesita los **4 MiB de PSRAM interna** como `main_ram`, agrega `--integrated-main-ram-size 0`.
- Los archivos generados por LiteX (incluyendo `software/include/generated/csr.h`, `variables.mak` y `regions.ld`) quedan en `build/FPGBC_unal_platform/`.

### Paso 3: Incluir el driver `gfx` en el firmware del juego

Agrega [`sw/gfx.h`](../sw/gfx.h) y [`sw/gfx.c`](../sw/gfx.c) en el `Makefile` de tu aplicación en `FPGBC_digital_UN/firmware/<tu_juego>/` (toma como plantilla `firmware/test/scene/Makefile` y `firmware/test/scene/linker.ld`):

```makefile
BUILD_DIR ?= ../../../build/FPGBC_unal_platform

include $(BUILD_DIR)/software/include/generated/variables.mak
include $(SOC_DIRECTORY)/software/common.mak

GFX_DIR := ../../../soc/FPGBC_pantalla/sw
INCLUDES += -I../.. -I$(GFX_DIR)
OBJECTS = crt0.o main.o gfx.o
VPATH = $(BIOS_DIRECTORY):$(BIOS_DIRECTORY)/cmds:$(CPU_DIRECTORY):$(GFX_DIR)
```

Luego compila y carga el binario sobre el puerto serie (GB Link) con `litex_term`:

```sh
cd firmware/test/scene
make
litex_term /dev/ttyUSB0 --kernel=demo.bin
```

> **Instanciación en otros targets LiteX:** si integras `VideoSceneMIPIDSIPHY` en un target distinto a `FPGBC_unal_target.py`, instáncialo como `self.video_scene = VideoSceneMIPIDSIPHY(...)` (ver [`gateware/cores/video_scene.py`](../gateware/cores/video_scene.py)) con dominios `sys`, `mipi_byte` (**55 MHz**) y `mipi_hs` (**220 MHz**). El cruce `sys -> mipi_byte` se resuelve internamente con [`scene_cmd_cdc`](../rtl/video_source/scene_cmd_cdc.v).

---

## 2. Sistema de coordenadas y capas

La pantalla física es de **720 × 720 píxeles**, pero la API trabaja en una **rejilla lógica de 120 × 120** (cada píxel lógico equivale a `6 × 6` píxeles físicos):

- **Origen `(0, 0)`**: esquina superior izquierda.
- **Rango visible**: `x` en `0..119`, `y` en `0..119`.
- **Coordenadas de sprite (`int8_t`, `-128..127`)**: permiten que un sprite entre o salga suavemente por los bordes sin romperse. Un sprite de `16 × 16` es visible (parcial o totalmente) cuando `x` e `y` están en `-15..119`; por ejemplo, `x = -16` lo deja justo fuera del borde izquierdo.
- **Tamaño de cada sprite**: **16 × 16** píxeles lógicos (`96 × 96` físicos).
- **Franja del HUD**: parte superior, filas lógicas `y = 0..7` (15 columnas de `8 × 8` píxeles lógicos).

### Prioridad de capas (de adelante hacia atrás)

Cuando varios elementos opacos coinciden en el mismo píxel, gana el de mayor prioridad:

1. **HUD** (texto superior, color fijo amarillo `#FFF080`)
2. **Sprite 0**
3. **Sprite 1**
4. **Sprite 2**
5. **Fondo** (imagen ROM de 24 × 24 escalada a toda la pantalla)

Los píxeles con bit `0` en el patrón de un sprite o carácter del HUD son **transparentes**. El color negro (`GFX_RGB(0, 0, 0)`) en un píxel con bit `1` sigue siendo **opaco** y tapa las capas inferiores.

### Estado inicial tras reset

Al salir de reset, antes del primer `gfx_commit()`, la pantalla ya muestra una escena inicial:

- **HUD**: `"PUNTOS:0000    "` (15 columnas).
- **Sprites**: los tres slots arrancan **habilitados** en `y = 10`:
  - `id = 0`: invasor (`GFX_PAT_INVADER`), `(12, 10)`, color `#FF40A0`
  - `id = 1`: platillo (`GFX_PAT_SAUCER`), `(65, 10)`, color `#FF0000`
  - `id = 2`: cañón (`GFX_PAT_CANNON`), `(89, 10)`, color `#FF8800`

Si tu juego no usa alguno de los sprites desde el arranque, ocúltalo explícitamente con `gfx_sprite_hide(id)` antes del primer `gfx_commit()`.

---

## 3. Constantes disponibles

| Constante | Valor | Significado |
| :--- | :--- | :--- |
| `GFX_SCREEN_W`, `GFX_SCREEN_H` | `120` | Ancho y alto lógico de la pantalla |
| `GFX_MAX_SPRITES` | `3` | Slots de sprite disponibles (`id = 0, 1, 2`) |
| `GFX_SPRITE_W`, `GFX_SPRITE_H` | `16` | Tamaño lógico de un sprite |
| `GFX_PAT_INVADER` | `0` | Patrón ROM: invasor |
| `GFX_PAT_SAUCER` | `1` | Patrón ROM: platillo |
| `GFX_PAT_CANNON` | `2` | Patrón ROM: cañón |
| `GFX_HUD_COLS` | `15` | Columnas de texto en el HUD (`col = 0..14`) |
| `GFX_RGB(r, g, b)` | 24 bits | Construye un color RGB888 (ej. `GFX_RGB(255, 0, 128)`) |

---

## 4. Referencia de funciones

### Arranque del panel

```c
bool gfx_is_panel_ready(void);
void gfx_wait_panel_ready(void);
```

- Llamar a `gfx_wait_panel_ready()` una sola vez al iniciar `main()` para esperar a que termine la secuencia de encendido del LCD.
- **Importante:** no llames a `gfx_commit(true)` antes de que `gfx_is_panel_ready()` sea `true`, ya que los cuadros no avanzan mientras el panel sigue inicializándose. (Si pruebas el firmware por UART sin el LCD conectado, ten en cuenta que `gfx_wait_panel_ready()` y `gfx_commit(true)` quedarán esperando.)

### Sprites

```c
void gfx_sprite_set(uint8_t id, int8_t x, int8_t y,
                    uint8_t pattern, uint32_t rgb888, bool enable);

void gfx_sprite_hide(uint8_t id);
```

- `id`: índice del sprite (`0..2`).
- `x`, `y`: esquina superior izquierda del sprite en la rejilla lógica (`-128..127`).
- `pattern`: `GFX_PAT_INVADER`, `GFX_PAT_SAUCER` o `GFX_PAT_CANNON`.
- `rgb888`: color de 24 bits (usar `GFX_RGB(r, g, b)` o literal hex como `0x00FF80`).
- `enable`: `true` para mostrarlo, `false` para ocultarlo.
- `gfx_sprite_hide(id)` es un atajo equivalente a llamar `gfx_sprite_set(id, ..., false)`.

### HUD (texto superior)

```c
void gfx_hud_putc(uint8_t col, char c);
void gfx_hud_puts(uint8_t col, const char *s);
void gfx_hud_u16(uint8_t col, uint16_t value, uint8_t digits);
```

- `col`: columna inicial (`0..14`; columnas fuera de rango se ignoran). Al reiniciar, el HUD muestra `"PUNTOS:0000    "`.
- `c`: carácter ASCII de 7 bits (`0..127`).
- `gfx_hud_u16(7, 42, 4)` escribe `"0042"` a partir de la columna 7 (acepta de 1 a 5 dígitos, rellena con ceros a la izquierda y recorta si supera la columna 14).

> **Caracteres disponibles en la fuente actual ([`hud_font.hex`](../rtl/video_source/hud_font.hex)):**
> actualmente solo tienen glifo definido los dígitos **`0`–`9`**, el símbolo **`:`** y las letras mayúsculas **`N`, `O`, `P`, `S`, `T`, `U`** (las necesarias para `"PUNTOS:"`). El espacio (`' '`) y cualquier otro código ASCII (incluidas minúsculas y las demás letras) se muestran **en blanco / transparentes**. Si el juego necesita más letras o símbolos, agrega sus glifos de `8 × 8` bytes en `rtl/video_source/hud_font.hex` y recompila el bitstream (ver sección 6).

### Publicación atómica (`COMMIT`) y VSync

```c
void gfx_commit(bool wait_vsync);
void gfx_wait_vsync(void);
```

- Todas las llamadas a `gfx_sprite_*` y `gfx_hud_*` se acumulan en una **tabla sombra** y **no** aparecen en pantalla hasta llamar a `gfx_commit(...)`.
- Al llamar `gfx_commit(true)`, todos los cambios se aplican juntos al inicio del siguiente cuadro (sin *tearing*) y la función espera hasta que el cuadro se haya publicado (útil para sincronizar el ritmo del juego a ~63 Hz, ~15,8 ms por cuadro).
- Si usas `gfx_commit(false)`, la función regresa enseguida mientras el hardware espera al siguiente VSync; si envías otro comando (`gfx_sprite_*` o `gfx_hud_*`) antes de que se aplique ese `COMMIT`, el driver esperará automáticamente a que `cmd_ready` vuelva a `1` tras el cambio de cuadro (no se pierden ni se mezclan comandos).
- **No es obligatorio llamar `gfx_commit()` en cada cuadro**: si nada cambia, la pantalla mantiene automáticamente la última escena publicada. La tabla sombra conserva sus valores entre cuadros, así que tampoco hace falta reenviar sprites o texto que no cambiaron.

---

## 5. Ejemplos de uso

En `FPGBC_digital_UN` ya existe una demo interactiva funcional en **`firmware/test/scene/main.c`** que permite mover los 3 sprites, cambiar patrón/color, ocultarlos y actualizar el puntaje del HUD desde la consola serie (`w/a/s/d`, `0/1/2`, `p`, `c`, `h`, `+`/`-`).

### Ejemplo 1: Inicialización típica de un juego en `FPGBC_digital_UN`

```c
#include <stdbool.h>
#include <stdint.h>

#include <generated/csr.h>
#include <irq.h>
#include <libbase/uart.h>
#include <lib_unal/game_buttons.h>

#include "gfx.h"

void escena_inicial(void) {
    gfx_wait_panel_ready();

    /* Enemigo arriba a la izquierda (magenta) */
    gfx_sprite_set(0, 16, 24, GFX_PAT_INVADER, GFX_RGB(255, 64, 200), true);

    /* Platillo en el centro (cian) */
    gfx_sprite_set(1, 52, 48, GFX_PAT_SAUCER, GFX_RGB(0, 220, 255), true);

    /* Cañón del jugador abajo (verde) */
    gfx_sprite_set(2, 52, 96, GFX_PAT_CANNON, GFX_RGB(80, 255, 80), true);

    /* Texto y puntaje en el HUD */
    gfx_hud_puts(0, "PUNTOS:");
    gfx_hud_u16(7, 0, 4);

    /* Publica toda la escena de una sola vez */
    gfx_commit(true);
}
```

### Ejemplo 2: Bucle de juego leyendo `game_buttons` (activos en bajo)

En `FPGBC_unal_target.py`, los 8 botones físicos (`game_buttons_n`: `A`, `B`, `START`, `SELECT`, `RIGHT`, `UP`, `DOWN`, `LEFT`) están activos en bajo con *pull-up* interno y sus desplazamientos de bit están definidos en `lib_unal/game_buttons.h`:

```c
static inline bool btn_pressed(uint32_t offset) {
    return (game_buttons_in_read() & (1u << offset)) == 0u;
}

int main(void) {
#ifdef CONFIG_CPU_HAS_INTERRUPT
    irq_setmask(0);
    irq_setie(1);
#endif
    uart_init();

    int8_t player_x = 52;
    int8_t enemy_x = 16;
    bool enemy_alive = true;
    uint16_t score = 0;

    escena_inicial();

    while (1) {
        /* 1. Leer botones físicos de la FPGBC y actualizar lógica */
        if (btn_pressed(GAME_BUTTONS_LEFT) && player_x > 0) {
            player_x -= 2;
        }
        if (btn_pressed(GAME_BUTTONS_RIGHT) && player_x < (GFX_SCREEN_W - GFX_SPRITE_W)) {
            player_x += 2;
        }

        if (enemy_alive) {
            enemy_x += 1;
            if (enemy_x > GFX_SCREEN_W) {
                enemy_x = -GFX_SPRITE_W; /* Reaparece por la izquierda */
            }
        }

        if (enemy_alive && hay_colision(player_x, enemy_x)) {
            enemy_alive = false;
            score += 100;
            gfx_sprite_hide(0);         /* Desactiva el enemigo */
            gfx_hud_u16(7, score, 4);   /* Actualiza solo el puntaje */
        }

        /* 2. Actualizar únicamente los sprites que se movieron */
        if (enemy_alive) {
            gfx_sprite_set(0, enemy_x, 24, GFX_PAT_INVADER, GFX_RGB(255, 64, 200), true);
        }
        gfx_sprite_set(2, player_x, 96, GFX_PAT_CANNON, GFX_RGB(80, 255, 80), true);

        /* 3. Publicar todo junto y esperar al próximo cuadro (~63 Hz) */
        gfx_commit(true);
    }
}
```

---

## 6. Personalización de gráficos en ROM

Si el equipo del juego quiere cambiar los sprites, la fuente del HUD o el fondo sin tocar Verilog:

| Recurso | Archivo | Formato |
| :--- | :--- | :--- |
| Patrón 0 (`GFX_PAT_INVADER`) | [`rtl/video_source/sprite_pattern.hex`](../rtl/video_source/sprite_pattern.hex) | 8 bytes (`8 × 8` bits, MSB a la izquierda, se escala ×2 a `16 × 16` lógicos) |
| Patrón 1 (`GFX_PAT_SAUCER`) | [`rtl/video_source/sprite_fixed_pattern.hex`](../rtl/video_source/sprite_fixed_pattern.hex) | 8 bytes (`8 × 8` bits, MSB a la izquierda) |
| Patrón 2 (`GFX_PAT_CANNON`) | [`rtl/video_source/sprite_cannon.hex`](../rtl/video_source/sprite_cannon.hex) | 8 bytes (`8 × 8` bits, MSB a la izquierda) |
| Fuente del HUD | [`rtl/video_source/hud_font.hex`](../rtl/video_source/hud_font.hex) | 128 glifos × 8 bytes a partir de `ASCII × 8` (bit 7 a la izquierda) |
| Fondo | [`rtl/video_source/video_image.hex`](../rtl/video_source/video_image.hex) | Imagen `24 × 24` RGB888 empaquetada (ver [formato en desarrollo.md](desarrollo.md#imagen-de-prueba)) |

Tras editar cualquiera de estos archivos es necesario recompilar el bitstream (y actualizar las referencias de simulación si ejecutas `make test`).

---

## 7. Referencia de hardware (CSRs sobre Wishbone)

Para depuración por UARTBone o integración directa en el SoC LiteX (`gateware/cores/video_scene.py`):

| Registro CSR | Acceso | Campos |
| :--- | :---: | :--- |
| `video_scene_sprite_cfg` | RW | `[1:0] id`, `[3:2] pattern`, `[4] enable`, `[12:5] x` (con signo), `[20:13] y` (con signo) |
| `video_scene_sprite_color` | RW | `[23:0] rgb` (RGB888) |
| `video_scene_hud_cfg` | RW | `[3:0] col` (`0..14`), `[11:4] char` (ASCII 7 bits) |
| `video_scene_cmd` | RW | `[1:0] op`: `1 = COMMIT`, `2 = WRITE_HUD`, `3 = SET_SPRITE` (`0` no dispara operación) |
| `video_scene_status` | RO | `[0] init_done`, `[1] ready`, `[2] lock`, `[3] iso`, `[4] cmd_ready`, `[5] commit_pending` |

**Orden de escritura por CSR / UARTBone:** comprobar `video_scene_status.cmd_ready == 1`, escribir primero los registros de datos (`sprite_color` + `sprite_cfg`, o `hud_cfg`) y por último escribir `video_scene_cmd` para disparar la transferencia CDC hacia `CLK_BYTE`.

---

## 8. Límites actuales (versión base)

- **3 sprites simultáneos** (`id = 0..2`) y **3 patrones fijos en ROM** (`0..2`).
- **Fuente HUD acotada** a `0–9`, `:`, `N, O, P, S, T, U` y espacio (ampliable editando `hud_font.hex`).
- **Fondo fijo en ROM** (`rtl/video_source/video_image.hex`).
- Si el juego necesita más sprites o cargar patrones/fondo dinámicamente desde cartucho/PSRAM, la firma de `gfx.h` se puede ampliar sin romper las funciones existentes.
