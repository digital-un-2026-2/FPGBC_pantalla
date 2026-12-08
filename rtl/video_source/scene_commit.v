// Control de publicación de los bancos de sprites y HUD en CLK_BYTE ↓.
module scene_commit (
    input CLK_BYTE,
    input RST_BYTE,
    input CMD_VALID,
    input SET_SPRITE,
    input WRITE_HUD,
    input COMMIT,
    input WRITE_PAT,
    input WRITE_BG,
    input WRITE_FONT,
    input FRAME_ADVANCE,

    output CMD_READY,
    output SPR_WR,
    output HUD_WR,
    output PAT_WR,
    output BG_WR,
    output FONT_WR,
    output SCENE_APPLY,
    output reg COMMIT_APPLIED
);
  reg PENDING;
  wire ACCEPT = CMD_VALID && CMD_READY;
  wire [5:0] SELECT = {SET_SPRITE, WRITE_HUD, COMMIT, WRITE_PAT, WRITE_BG, WRITE_FONT};
  wire REQUEST = ACCEPT && (SELECT == 6'b001000);

  assign CMD_READY = !RST_BYTE && !PENDING;
  assign SPR_WR = ACCEPT && (SELECT == 6'b100000);
  assign HUD_WR = ACCEPT && (SELECT == 6'b010000);
  assign PAT_WR = ACCEPT && (SELECT == 6'b000100);
  assign BG_WR = ACCEPT && (SELECT == 6'b000010);
  assign FONT_WR = ACCEPT && (SELECT == 6'b000001);
  assign SCENE_APPLY = !RST_BYTE && PENDING && FRAME_ADVANCE;

  always @(negedge CLK_BYTE) begin
    if (RST_BYTE) begin
      PENDING <= 1'b0;
      COMMIT_APPLIED <= 1'b0;
    end else begin
      if (SCENE_APPLY) PENDING <= 1'b0;
      else if (REQUEST) PENDING <= 1'b1;
      COMMIT_APPLIED <= SCENE_APPLY;
    end
  end
endmodule
