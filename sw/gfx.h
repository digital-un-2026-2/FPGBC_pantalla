#ifndef FPGBC_GFX_H
#define FPGBC_GFX_H

#include <stdbool.h>
#include <stdint.h>

/* Dimensiones de la rejilla lógica (escalada 6x a 720x720 en el LCD). */
#define GFX_SCREEN_W      120
#define GFX_SCREEN_H      120

/* Sprites: 3 slots (0..2), tamaño lógico 16x16 (96x96 píxeles físicos). */
#define GFX_MAX_SPRITES   3u
#define GFX_SPRITE_W      16
#define GFX_SPRITE_H      16

/* Patrones de sprite (3 patrones de 8x8 bits escalados 2x a 16x16 lógicos). */
#define GFX_MAX_PATTERNS  3u
#define GFX_PAT_INVADER   0u
#define GFX_PAT_SAUCER    1u
#define GFX_PAT_CANNON    2u

/* Fondo RGB888: rejilla de 24x24 (escalada 5x a 120x120 lógicos). */
#define GFX_BG_W          24u
#define GFX_BG_H          24u
#define GFX_BG_PIXELS     (GFX_BG_W * GFX_BG_H)

/* Rejilla de texto HUD: 15 columnas (0..14) x 15 filas (0..14), ASCII de 7 bits (128 glifos 8x8). */
#define GFX_HUD_COLS      15u
#define GFX_HUD_ROWS      15u
#define GFX_FONT_GLYPHS   128u
#define GFX_FONT_ROWS     8u

/* Helper para construir colores RGB888 de 24 bits. */
#define GFX_RGB(r, g, b) \
    ((((uint32_t)(r) & 0xFFu) << 16) | (((uint32_t)(g) & 0xFFu) << 8) | ((uint32_t)(b) & 0xFFu))

/* Estado del enlace MIPI DSI. */
bool gfx_is_panel_ready(void);
void gfx_wait_panel_ready(void);

/* Control de sprites (escriben en tabla sombra hasta gfx_commit). */
void gfx_sprite_set(uint8_t id, int8_t x, int8_t y,
                    uint8_t pattern, uint32_t rgb888, bool enable);
void gfx_sprite_hide(uint8_t id);

/* Control del HUD (fila 0 publica en gfx_commit; filas 1..14 escriben en rejilla). */
void gfx_hud_putc(uint8_t col, char c);
void gfx_hud_puts(uint8_t col, const char *s);
void gfx_hud_u16(uint8_t col, uint16_t value, uint8_t digits);
void gfx_hud_putc_at(uint8_t col, uint8_t row, char c);
void gfx_hud_puts_at(uint8_t col, uint8_t row, const char *s);
void gfx_hud_clear_row(uint8_t row);
void gfx_hud_clear_all(void);

/* Carga dinámica de patrones de sprite, fondo y fuente del HUD. */
void gfx_pattern_load(uint8_t pattern_id, const uint8_t rows[8]);
void gfx_bg_set_pixel(uint8_t x, uint8_t y, uint32_t rgb888);
void gfx_bg_fill(uint32_t rgb888);
void gfx_bg_load(const uint32_t pixels[GFX_BG_PIXELS]);
void gfx_font_load_glyph(char ascii, const uint8_t rows[8]);
void gfx_font_clear(void);

/* Publicación atómica al inicio del siguiente cuadro (VSync). */
void gfx_commit(bool wait_vsync);
void gfx_wait_vsync(void);

#endif /* FPGBC_GFX_H */
