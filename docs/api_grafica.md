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
| `GFX_MAX_PATTERNS` | `3` | Patrones de sprite disponibles (`0..2`, cada uno `8 × 8` bits) |
| `GFX_PAT_INVADER` | `0` | Patrón por defecto: invasor (sobrescribible en RAM) |
| `GFX_PAT_SAUCER` | `1` | Patrón por defecto: platillo (sobrescribible en RAM) |
| `GFX_PAT_CANNON` | `2` | Patrón por defecto: cañón (sobrescribible en RAM) |
| `GFX_BG_W`, `GFX_BG_H` | `24` | Ancho y alto de la rejilla de fondo RGB888 (escalada ×5 a `120 × 120`) |
| `GFX_BG_PIXELS` | `576` | Total de píxeles del fondo (`24 × 24`) |
| `GFX_HUD_COLS` | `15` | Columnas de texto en el HUD (`col = 0..14`) |
| `GFX_HUD_ROWS` | `15` | Filas de texto en el HUD (`row = 0..14`; fila `0` con doble banco atómico y filas `1..14` en rejilla completa) |
| `GFX_FONT_GLYPHS` | `128` | Glifos ASCII de 7 bits en la memoria de fuente (`0..127`) |
| `GFX_FONT_ROWS` | `8` | Filas de 8 bits por cada glifo del HUD |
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

### HUD (rejilla de texto 15 × 15)

```c
void gfx_hud_putc(uint8_t col, char c);
void gfx_hud_puts(uint8_t col, const char *s);
void gfx_hud_u16(uint8_t col, uint16_t value, uint8_t digits);
void gfx_hud_putc_at(uint8_t col, uint8_t row, char c);
void gfx_hud_puts_at(uint8_t col, uint8_t row, const char *s);
void gfx_hud_clear_row(uint8_t row);
void gfx_hud_clear_all(void);
```

- `col`: columna (`0..14`; columnas fuera de rango se ignoran). Al reiniciar, la fila `0` muestra `"PUNTOS:0000    "` y las filas `1..14` permanecen transparentes hasta su primera escritura.
- `row`: fila (`0..14`). La fila `0` conserva publicación atómica al hacer `gfx_commit()`; las filas `1..14` escriben directamente en la memoria de rejilla `15 × 15`.
- `c`: carácter ASCII de 7 bits (`0..127`).
- `gfx_hud_u16(7, 42, 4)` escribe `"0042"` a partir de la columna 7 (acepta de 1 a 5 dígitos, rellena con ceros a la izquierda y recorta si supera la columna 14).

> **Caracteres por defecto en la fuente inicial ([`hud_font.hex`](../rtl/video_source/hud_font.hex)):**
> al salir de reset solo tienen glifo precargado los dígitos **`0`–`9`**, el símbolo **`:`** y las letras mayúsculas **`N`, `O`, `P`, `S`, `T`, `U`** (las necesarias para `"PUNTOS:"`). El resto de códigos ASCII arranca vacío hasta cargarlos en tiempo de ejecución con `gfx_font_load_glyph()` (ver subsección siguiente) o modificar `hud_font.hex`.

### Carga dinámica de gráficos (sprites, fondo y fuente HUD)

Los juegos cargados desde cartucho o serial pueden reemplazar los patrones de sprite, el fondo `24 × 24` y la fuente del HUD **en tiempo de ejecución sin resintetizar la FPGA**:

```c
void gfx_pattern_load(uint8_t pattern_id, const uint8_t rows[8]);

void gfx_bg_set_pixel(uint8_t x, uint8_t y, uint32_t rgb888);
void gfx_bg_fill(uint32_t rgb888);
void gfx_bg_load(const uint32_t pixels[GFX_BG_PIXELS]);

void gfx_font_load_glyph(char ascii, const uint8_t rows[8]);
void gfx_font_clear(void);
```

- **`gfx_pattern_load(pattern_id, rows)`**: escribe las 8 filas de 8 bits del patrón `pattern_id` (`0..2`). En cada byte el bit 7 (`0x80`) es el píxel izquierdo; el hardware escala cada bit a `2 × 2` píxeles lógicos (`16 × 16` total).
- **`gfx_bg_set_pixel(x, y, rgb888)`**: escribe el color RGB888 de la celda `(x, y)` del fondo (`x`, `y` en `0..23`, dirección interna `y * 24 + x`).
- **`gfx_bg_fill(rgb888)`**: rellena las 576 celdas del fondo con un color sólido.
- **`gfx_bg_load(pixels)`**: carga las 576 palabras RGB888 en orden fila por fila (*row-major*, `pixels[y * 24 + x]`).
- **`gfx_font_load_glyph(ascii, rows)`**: escribe las 8 filas de 8 bits (bit 7 a la izquierda) del carácter `ascii & 0x7F` en la memoria de fuente del HUD.
- **`gfx_font_clear()`**: pone en `0` los 128 × 8 bytes de la fuente (útil antes de cargar el juego de caracteres propio).

> **Efecto y rendimiento:** estas escrituras modifican directamente las memorias internas del motor de vídeo (`PATTERN`, `COLORS` y `FONT`) sin esperar `gfx_commit()` ni activar `commit_pending`. Cargar los 3 patrones, el fondo completo y toda la fuente toma menos de **0,2 ms**; lo recomendado es hacerlo una vez al inicializar el juego (tras `gfx_wait_panel_ready()` y con sprites ocultos antes del primer `gfx_commit(true)`).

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

### Ejemplo 3: Cargar sprites, fondo y fuente dinámicamente al iniciar el juego

```c
static const uint8_t pat_raqueta[8] = {
    0xC0, 0xC0, 0xC0, 0xC0, 0xC0, 0xC0, 0xC0, 0xC0
};
static const uint8_t pat_pelota[8] = {
    0xC0, 0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
};
static const uint8_t glifo_A[8] = {
    0x3C, 0x66, 0x66, 0x7E, 0x66, 0x66, 0x66, 0x00
};

void cargar_assets(void) {
    gfx_wait_panel_ready();

    /* 1. Patrones de sprite */
    gfx_pattern_load(GFX_PAT_INVADER, pat_raqueta);
    gfx_pattern_load(GFX_PAT_SAUCER,  pat_pelota);

    /* 2. Fondo 24x24 */
    gfx_bg_fill(GFX_RGB(0x0A, 0x2A, 0x18));
    for (uint8_t x = 0; x < GFX_BG_W; ++x) {
        gfx_bg_set_pixel(x, 0,  GFX_RGB(0xC8, 0xC8, 0xC8));
        gfx_bg_set_pixel(x, 23, GFX_RGB(0xC8, 0xC8, 0xC8));
    }

    /* 3. Glifos del HUD */
    gfx_font_clear();
    gfx_font_load_glyph('A', glifo_A);
}
```

---

## 6. Gráficos por defecto en ROM vs. carga dinámica

Los archivos `.hex` de `rtl/video_source/` definen el **contenido inicial tras configuración/reset** de la FPGA:

| Recurso | Archivo por defecto | Formato | Carga en ejecución (`gfx.h`) |
| :--- | :--- | :--- | :--- |
| Patrón 0 (`GFX_PAT_INVADER`) | [`rtl/video_source/sprite_pattern.hex`](../rtl/video_source/sprite_pattern.hex) | 8 bytes (`8 × 8` bits, MSB a la izquierda, escalado ×2) | `gfx_pattern_load(0, rows)` |
| Patrón 1 (`GFX_PAT_SAUCER`) | [`rtl/video_source/sprite_fixed_pattern.hex`](../rtl/video_source/sprite_fixed_pattern.hex) | 8 bytes (`8 × 8` bits, MSB a la izquierda) | `gfx_pattern_load(1, rows)` |
| Patrón 2 (`GFX_PAT_CANNON`) | [`rtl/video_source/sprite_cannon.hex`](../rtl/video_source/sprite_cannon.hex) | 8 bytes (`8 × 8` bits, MSB a la izquierda) | `gfx_pattern_load(2, rows)` |
| Fuente del HUD | [`rtl/video_source/hud_font.hex`](../rtl/video_source/hud_font.hex) | 128 glifos × 8 bytes en `ASCII × 8` (bit 7 a la izquierda) | `gfx_font_load_glyph(c, rows)` / `gfx_font_clear()` |
| Fondo | [`rtl/video_source/video_image.hex`](../rtl/video_source/video_image.hex) | Imagen `24 × 24` RGB888 (ver [desarrollo.md](desarrollo.md#imagen-de-prueba)) | `gfx_bg_set_pixel()` / `gfx_bg_fill()` / `gfx_bg_load()` |

- **Para juegos en cartucho o múltiples juegos sobre un mismo bitstream:** usa las funciones de carga dinámica de `gfx.h` durante el arranque del firmware; no hace falta editar `.hex` ni resintetizar la FPGA.
- **Para cambiar la pantalla de arranque por defecto:** edita los `.hex` y recompila el bitstream (actualizando las referencias si ejecutas `make test`).

---

## 7. Referencia de hardware (CSRs sobre Wishbone)

Para depuración por UARTBone o integración directa en el SoC LiteX (`gateware/cores/video_scene.py`):

| Registro CSR | Acceso | Campos |
| :--- | :---: | :--- |
| `video_scene_sprite_cfg` | RW | `[1:0] id`, `[3:2] pattern`, `[4] enable`, `[12:5] x` (con signo), `[20:13] y` (con signo) |
| `video_scene_sprite_color` | RW | `[23:0] rgb` (RGB888) |
| `video_scene_hud_cfg` | RW | `[3:0] col` (`0..14`), `[11:4] char` (ASCII 7 bits) |
| `video_scene_mem_addr` | RW | `[9:0] addr`: patrón (`0..23` = `{pat[1:0], row[2:0]}`), fondo (`0..575` = `y * 24 + x`) o fuente (`0..1023` = `{ascii[6:0], row[2:0]}`) |
| `video_scene_mem_data` | RW | `[23:0] data`: `[7:0]` fila de bits para patrón/fuente; `[23:0]` color RGB888 para fondo |
| `video_scene_cmd` | RW | `[2:0] op`: `1 = COMMIT`, `2 = WRITE_HUD`, `3 = SET_SPRITE`, `4 = WRITE_PAT`, `5 = WRITE_BG`, `6 = WRITE_FONT` (`0` y `7` sin efecto) |
| `video_scene_status` | RO | `[0] init_done`, `[1] ready`, `[2] lock`, `[3] iso`, `[4] cmd_ready`, `[5] commit_pending` |

**Orden de escritura por CSR / UARTBone:** comprobar `video_scene_status.cmd_ready == 1`, escribir primero los registros de datos (`sprite_color` + `sprite_cfg`, `hud_cfg`, o `mem_addr` + `mem_data`) y por último escribir `video_scene_cmd` para disparar la transferencia CDC hacia `CLK_BYTE`.

---

## 8. Límites actuales

- **3 sprites simultáneos** (`id = 0..2`) y **3 patrones simultáneos** (`0..2`, `8 × 8` bits escalados ×2 a `16 × 16` lógicos), recargables dinámicamente desde software.
- **Fondo de `24 × 24` RGB888** (escalado ×5 a `120 × 120` lógicos), recargable dinámicamente en BSRAM dual-port (`DPX9B`).
- **HUD de 15 columnas** en `y = 0..7` con color fijo `#FFF080` y **128 glifos `8 × 8`** recargables dinámicamente en BSRAM dual-port (`DPX9B`).
- Las escrituras de patrones, fondo y fuente (`op = 4, 5, 6`) se aplican de inmediato en la memoria activa sin doble búfer; se recomienda realizarlas en inicialización o durante pausas entre escenas.
