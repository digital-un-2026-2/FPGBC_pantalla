# API gráfica FPGBC (`video_scene`)

Guía de uso del subsistema de pantalla para el equipo de desarrollo del juego.

El motor gráfico en hardware (`video_source` + `VideoSceneMIPIDSIPHY`) dibuja la pantalla completa a **~63 Hz** de forma automática. El firmware del juego **no dibuja píxeles** ni tiene que refrescar el LCD: solo envía comandos ligeros para mover/mostrar/ocultar sprites, escribir texto en el HUD y publicar cambios con `gfx_commit()`.

---

## 1. Archivos que deben incluir

Agrega estos dos archivos al firmware del SoC LiteX (que ya genera `<generated/csr.h>`):

- [`sw/gfx.h`](../sw/gfx.h)
- [`sw/gfx.c`](../sw/gfx.c)

> **Nota sobre el nombre del periférico en LiteX:** el driver espera que en el SoC el módulo se instancie como `self.video_scene = VideoSceneMIPIDSIPHY(...)`.

---

## 2. Sistema de coordenadas y capas

La pantalla física es de **720 × 720 píxeles**, pero la API trabaja en una **rejilla lógica de 120 × 120** (cada píxel lógico equivale a `6 × 6` píxeles físicos):

- **Origen `(0, 0)`**: esquina superior izquierda.
- **Rango visible**: `x` en `0..119`, `y` en `0..119`.
- **Coordenadas de sprite (`int8_t`, `-128..127`)**: permiten que un sprite entre o salga suavemente por los bordes sin romperse.
- **Tamaño de cada sprite**: **16 × 16** píxeles lógicos (`96 × 96` físicos).
- **Franja del HUD**: parte superior, filas lógicas `y = 0..7` (15 columnas de `8 × 8` píxeles lógicos).

### Prioridad de capas (de adelante hacia atrás)

Cuando varios elementos opacos coinciden en el mismo píxel, gana el de mayor prioridad:

1. **HUD** (texto superior)
2. **Sprite 0**
3. **Sprite 1**
4. **Sprite 2**
5. **Fondo** (imagen ROM de 24 × 24 escalada a toda la pantalla)

Los píxeles con bit `0` en el patrón de un sprite o carácter del HUD son **transparentes**.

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

- `col`: columna inicial (`0..14`). Al reiniciar, el HUD muestra `"PUNTOS:0000    "`.
- `c`: carácter ASCII de 7 bits (`0..127`).
- `gfx_hud_u16(7, 42, 4)` escribe `"0042"` a partir de la columna 7.

### Publicación atómica (`COMMIT`) y VSync

```c
void gfx_commit(bool wait_vsync);
void gfx_wait_vsync(void);
```

- Todas las llamadas a `gfx_sprite_*` y `gfx_hud_*` se acumulan en una **tabla sombra** y **no** aparecen en pantalla hasta llamar a `gfx_commit(...)`.
- Al llamar `gfx_commit(true)`, todos los cambios se aplican juntos al inicio del siguiente cuadro (sin *tearing*) y la función espera hasta que el cuadro se haya publicado (útil para sincronizar el ritmo del juego).
- **No es obligatorio llamar `gfx_commit()` en cada cuadro**: si nada cambia, la pantalla mantiene automáticamente la última escena publicada. Tampoco hace falta reenviar sprites que no se movieron.

---

## 5. Ejemplos de uso

### Ejemplo 1: Mostrar sprites y texto inicial

```c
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

### Ejemplo 2: Mover el jugador, ocultar un enemigo y sumar puntos

```c
void game_loop(void) {
    int8_t player_x = 52;
    int8_t enemy_x = 16;
    bool enemy_alive = true;
    uint16_t score = 0;

    escena_inicial();

    while (1) {
        /* 1. Leer botones y actualizar lógica del juego */
        if (boton_izquierda() && player_x > 0) {
            player_x -= 2;
        }
        if (boton_derecha() && player_x < (GFX_SCREEN_W - GFX_SPRITE_W)) {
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

## 6. Referencia de hardware (CSRs sobre Wishbone)

Para depuración por UARTBone o integración en el SoC LiteX (`gateware/cores/video_scene.py`):

| Registro CSR | Acceso | Campos |
| :--- | :---: | :--- |
| `video_scene_sprite_cfg` | RW | `[1:0] id`, `[3:2] pattern`, `[4] enable`, `[12:5] x` (con signo), `[20:13] y` (con signo) |
| `video_scene_sprite_color` | RW | `[23:0] rgb` (RGB888) |
| `video_scene_hud_cfg` | RW | `[3:0] col` (`0..14`), `[11:4] char` (ASCII 7 bits) |
| `video_scene_cmd` | RW | `[1:0] op`: `1 = COMMIT`, `2 = WRITE_HUD`, `3 = SET_SPRITE` |
| `video_scene_status` | RO | `[0] init_done`, `[1] ready`, `[2] lock`, `[3] iso`, `[4] cmd_ready`, `[5] commit_pending` |

---

## 7. Límites actuales (versión base)

- **3 sprites simultáneos** (`id = 0..2`) y **3 patrones fijos en ROM** (`0..2`).
- **Fondo fijo en ROM** (`rtl/video_source/video_image.hex`).
- Si el juego necesita más sprites o cargar patrones/fondo dinámicamente desde cartucho/PSRAM, la firma de `gfx.h` se puede ampliar sin romper las funciones existentes.
