// Fuente de payload RGB888 en CLK_BYTE; no arma paquetes DSI.
module video_source (
    input CLK_BYTE,
    input RST_BYTE,  // Síncrono en ↓ para el datapath; común con los vecinos.
    input INIT_DONE,
    input VID_RD,
    input CMD_VALID,
    input SET_SPRITE,
    input WRITE_HUD,
    input COMMIT,
    input [3:0] HUD_ROW,
    input [3:0] HUD_COL,
    input [7:0] HUD_CHAR,
    input [1:0] SPR_ID,
    input signed [7:0] SPR_X, SPR_Y,
    input [23:0] SPR_COLOR,
    input [1:0] SPR_PATTERN,
    input SPR_ENABLE,
    input WRITE_PAT,
    input WRITE_BG,
    input WRITE_FONT,
    input [9:0] MEM_ADDR,
    input [23:0] MEM_DATA,

    output VID_REQ,
    output VID_LINE_RDY,
    output [15:0] VID_WORD,
    output [6:0] PIX_X,
    output [6:0] PIX_Y,
    output CMD_READY,
    output COMMIT_APPLIED,
    output FRAME_ADVANCE
);
  wire ADV, AT_START;
  wire PIX_ADV;
  wire SPR_WR, HUD_WR, PAT_WR, BG_WR, FONT_WR, SCENE_APPLY;
  wire [1:0] RGB_PHASE;
  wire [6:0] NEXT_PIX_X, NEXT_PIX_Y;
  wire signed [7:0] SPR0_X, SPR0_Y, SPR1_X, SPR1_Y, SPR2_X, SPR2_Y;
  wire [23:0] SPR0_COLOR, SPR1_COLOR, SPR2_COLOR;
  wire [1:0] SPR0_PATTERN, SPR1_PATTERN, SPR2_PATTERN;
  wire SPR0_ENABLE, SPR1_ENABLE, SPR2_ENABLE;
  wire [23:0] BG_RGB, SPR0_RGB, SPR1_RGB, SPR2_RGB, HUD_RGB, RGB;
  wire SPR0_OPAQUE, SPR1_OPAQUE, SPR2_OPAQUE, HUD_OPAQUE;

  video_timing timing (
      .RST_BYTE(RST_BYTE), .INIT_DONE(INIT_DONE), .AT_START(AT_START), .VID_RD(VID_RD),
      .VID_REQ(VID_REQ), .VID_LINE_RDY(VID_LINE_RDY), .ADV(ADV)
  );

  v_count count (
      .CLK_BYTE(CLK_BYTE), .RST_BYTE(RST_BYTE), .ADV(ADV),
      .RGB_PHASE(RGB_PHASE), .AT_START(AT_START), .LINE_END(),
      .PIX_X(PIX_X), .PIX_Y(PIX_Y),
      .NEXT_PIX_X(NEXT_PIX_X), .NEXT_PIX_Y(NEXT_PIX_Y), .PIX_ADV(PIX_ADV),
      .FRAME_ADVANCE(FRAME_ADVANCE)
  );

  background_rom background (
      .CLK_BYTE(CLK_BYTE), .RST_BYTE(RST_BYTE), .PIX_ADV(PIX_ADV),
      .NEXT_PIX_X(NEXT_PIX_X), .NEXT_PIX_Y(NEXT_PIX_Y),
      .BG_WR(BG_WR), .BG_ADDR(MEM_ADDR), .BG_DATA(MEM_DATA),
      .RGB(BG_RGB)
  );

  scene_commit commit_control (
      .CLK_BYTE(CLK_BYTE), .RST_BYTE(RST_BYTE), .FRAME_ADVANCE(FRAME_ADVANCE),
      .CMD_VALID(CMD_VALID), .SET_SPRITE(SET_SPRITE), .WRITE_HUD(WRITE_HUD), .COMMIT(COMMIT),
      .WRITE_PAT(WRITE_PAT), .WRITE_BG(WRITE_BG), .WRITE_FONT(WRITE_FONT),
      .CMD_READY(CMD_READY), .SPR_WR(SPR_WR), .HUD_WR(HUD_WR),
      .PAT_WR(PAT_WR), .BG_WR(BG_WR), .FONT_WR(FONT_WR),
      .SCENE_APPLY(SCENE_APPLY), .COMMIT_APPLIED(COMMIT_APPLIED)
  );

  // Publica ambas capas en el mismo ↓ en que el raster vuelve a (0,0).
  sprite_table sprites (
      .CLK_BYTE(CLK_BYTE), .RST_BYTE(RST_BYTE), .SPR_WR(SPR_WR), .SPR_ID(SPR_ID),
      .SPR_X(SPR_X), .SPR_Y(SPR_Y), .SPR_COLOR(SPR_COLOR), .SPR_PATTERN(SPR_PATTERN),
      .SPR_ENABLE(SPR_ENABLE), .SPR_APPLY(SCENE_APPLY),
      .SPR0_X(SPR0_X), .SPR0_Y(SPR0_Y), .SPR0_COLOR(SPR0_COLOR),
      .SPR0_PATTERN(SPR0_PATTERN), .SPR0_ENABLE(SPR0_ENABLE),
      .SPR1_X(SPR1_X), .SPR1_Y(SPR1_Y), .SPR1_COLOR(SPR1_COLOR),
      .SPR1_PATTERN(SPR1_PATTERN), .SPR1_ENABLE(SPR1_ENABLE),
      .SPR2_X(SPR2_X), .SPR2_Y(SPR2_Y), .SPR2_COLOR(SPR2_COLOR),
      .SPR2_PATTERN(SPR2_PATTERN), .SPR2_ENABLE(SPR2_ENABLE)
  );

  // Las máscaras usan la misma coordenada actual.
  sprite_layer sprite0 (
      .CLK_BYTE(CLK_BYTE), .PAT_WR(PAT_WR), .PAT_ADDR(MEM_ADDR[4:0]), .PAT_DATA(MEM_DATA[7:0]),
      .PIX_X(PIX_X), .PIX_Y(PIX_Y), .SPR_X(SPR0_X), .SPR_Y(SPR0_Y),
      .SPR_PATTERN(SPR0_PATTERN), .SPR_ENABLE(SPR0_ENABLE), .SPR_COLOR(SPR0_COLOR),
      .SPR_OPAQUE(SPR0_OPAQUE), .SPR_RGB(SPR0_RGB)
  );
  sprite_layer sprite1 (
      .CLK_BYTE(CLK_BYTE), .PAT_WR(PAT_WR), .PAT_ADDR(MEM_ADDR[4:0]), .PAT_DATA(MEM_DATA[7:0]),
      .PIX_X(PIX_X), .PIX_Y(PIX_Y), .SPR_X(SPR1_X), .SPR_Y(SPR1_Y),
      .SPR_PATTERN(SPR1_PATTERN), .SPR_ENABLE(SPR1_ENABLE), .SPR_COLOR(SPR1_COLOR),
      .SPR_OPAQUE(SPR1_OPAQUE), .SPR_RGB(SPR1_RGB)
  );
  sprite_layer sprite2 (
      .CLK_BYTE(CLK_BYTE), .PAT_WR(PAT_WR), .PAT_ADDR(MEM_ADDR[4:0]), .PAT_DATA(MEM_DATA[7:0]),
      .PIX_X(PIX_X), .PIX_Y(PIX_Y), .SPR_X(SPR2_X), .SPR_Y(SPR2_Y),
      .SPR_PATTERN(SPR2_PATTERN), .SPR_ENABLE(SPR2_ENABLE), .SPR_COLOR(SPR2_COLOR),
      .SPR_OPAQUE(SPR2_OPAQUE), .SPR_RGB(SPR2_RGB)
  );
  hud_layer hud (
      .CLK_BYTE(CLK_BYTE), .RST_BYTE(RST_BYTE),
      .HUD_WR(HUD_WR), .HUD_ROW(HUD_ROW), .HUD_COL(HUD_COL), .HUD_CHAR(HUD_CHAR), .HUD_APPLY(SCENE_APPLY),
      .FONT_WR(FONT_WR), .FONT_ADDR(MEM_ADDR), .FONT_DATA(MEM_DATA[7:0]),
      .PIX_ADV(PIX_ADV), .NEXT_PIX_X(NEXT_PIX_X), .NEXT_PIX_Y(NEXT_PIX_Y),
      .PIX_X(PIX_X), .PIX_Y(PIX_Y), .HUD_OPAQUE(HUD_OPAQUE), .HUD_RGB(HUD_RGB)
  );
  assign RGB = HUD_OPAQUE  ? HUD_RGB  :
               SPR0_OPAQUE ? SPR0_RGB :
               SPR1_OPAQUE ? SPR1_RGB :
               SPR2_OPAQUE ? SPR2_RGB : BG_RGB;

  rgb_word_packer packer (
      .RGB(RGB), .RGB_PHASE(RGB_PHASE), .VID_WORD(VID_WORD)
  );
endmodule
