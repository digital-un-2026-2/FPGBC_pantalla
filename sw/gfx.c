#include "gfx.h"

#include <generated/csr.h>

/* Códigos de operación de video_scene_cmd.op (gateware/cores/video_scene.py). */
#define GFX_OP_COMMIT      1u
#define GFX_OP_WRITE_HUD   2u
#define GFX_OP_SET_SPRITE  3u

/* Máscaras de estado en video_scene_status. */
#define GFX_STATUS_INIT_DONE      (1u << CSR_VIDEO_SCENE_STATUS_INIT_DONE_OFFSET)
#define GFX_STATUS_CMD_READY      (1u << CSR_VIDEO_SCENE_STATUS_CMD_READY_OFFSET)
#define GFX_STATUS_COMMIT_PENDING (1u << CSR_VIDEO_SCENE_STATUS_COMMIT_PENDING_OFFSET)

static inline void gfx_wait_cmd_ready(void) {
    while ((video_scene_status_read() & GFX_STATUS_CMD_READY) == 0u) {
        /* Espera a que el puente CDC (scene_cmd_cdc) acepte el siguiente comando. */
    }
}

bool gfx_is_panel_ready(void) {
    return (video_scene_status_read() & GFX_STATUS_INIT_DONE) != 0u;
}

void gfx_wait_panel_ready(void) {
    while (!gfx_is_panel_ready()) {
        /* Espera a que init_sequencer termine la inicialización LPDT del LCD. */
    }
}

void gfx_sprite_set(uint8_t id, int8_t x, int8_t y,
                    uint8_t pattern, uint32_t rgb888, bool enable) {
    if (id >= GFX_MAX_SPRITES) {
        return;
    }

    uint32_t cfg =
        (((uint32_t)(id & 0x3u))           << CSR_VIDEO_SCENE_SPRITE_CFG_ID_OFFSET)      |
        (((uint32_t)(pattern & 0x3u))      << CSR_VIDEO_SCENE_SPRITE_CFG_PATTERN_OFFSET) |
        (((uint32_t)(enable ? 1u : 0u))    << CSR_VIDEO_SCENE_SPRITE_CFG_ENABLE_OFFSET)  |
        (((uint32_t)((uint8_t)x))          << CSR_VIDEO_SCENE_SPRITE_CFG_X_OFFSET)       |
        (((uint32_t)((uint8_t)y))          << CSR_VIDEO_SCENE_SPRITE_CFG_Y_OFFSET);

    gfx_wait_cmd_ready();
    video_scene_sprite_color_write(rgb888 & 0xFFFFFFu);
    video_scene_sprite_cfg_write(cfg);
    video_scene_cmd_write(GFX_OP_SET_SPRITE);
}

void gfx_sprite_hide(uint8_t id) {
    gfx_sprite_set(id, 0, 0, 0u, 0u, false);
}

void gfx_hud_putc(uint8_t col, char c) {
    if (col >= GFX_HUD_COLS) {
        return;
    }

    uint32_t cfg =
        (((uint32_t)(col & 0xFu))          << CSR_VIDEO_SCENE_HUD_CFG_COL_OFFSET)  |
        (((uint32_t)((uint8_t)c & 0x7Fu))  << CSR_VIDEO_SCENE_HUD_CFG_CHAR_OFFSET);

    gfx_wait_cmd_ready();
    video_scene_hud_cfg_write(cfg);
    video_scene_cmd_write(GFX_OP_WRITE_HUD);
}

void gfx_hud_puts(uint8_t col, const char *s) {
    if (s == 0) {
        return;
    }
    while (*s != '\0' && col < GFX_HUD_COLS) {
        gfx_hud_putc(col++, *s++);
    }
}

void gfx_hud_u16(uint8_t col, uint16_t value, uint8_t digits) {
    if (digits == 0u || col >= GFX_HUD_COLS) {
        return;
    }
    if (digits > 5u) {
        digits = 5u;
    }

    char buf[5];
    for (int i = (int)digits - 1; i >= 0; --i) {
        buf[i] = (char)('0' + (value % 10u));
        value /= 10u;
    }
    for (uint8_t i = 0u; i < digits && (uint8_t)(col + i) < GFX_HUD_COLS; ++i) {
        gfx_hud_putc((uint8_t)(col + i), buf[i]);
    }
}

void gfx_wait_vsync(void) {
    while ((video_scene_status_read() & GFX_STATUS_COMMIT_PENDING) != 0u) {
        /* Espera a que video_source aplique el COMMIT en FRAME_ADVANCE. */
    }
}

void gfx_commit(bool wait_vsync) {
    gfx_wait_cmd_ready();
    video_scene_cmd_write(GFX_OP_COMMIT);
    if (wait_vsync) {
        gfx_wait_vsync();
    }
}
