`timescale 1ns/1ps

module scene_cmd_cdc_TB;
  reg CLK_SYS = 1'b0;
  reg RST_SYS = 1'b1;
  reg SYS_CMD_VALID = 1'b0;
  reg SYS_SET_SPRITE = 1'b0;
  reg SYS_WRITE_HUD = 1'b0;
  reg SYS_COMMIT = 1'b0;
  reg [3:0] SYS_HUD_ROW = 4'd0;
  reg [3:0] SYS_HUD_COL = 4'd0;
  reg [7:0] SYS_HUD_CHAR = 8'd0;
  reg [1:0] SYS_SPR_ID = 2'd0;
  reg signed [7:0] SYS_SPR_X = 8'sd0;
  reg signed [7:0] SYS_SPR_Y = 8'sd0;
  reg [23:0] SYS_SPR_COLOR = 24'd0;
  reg [1:0] SYS_SPR_PATTERN = 2'd0;
  reg SYS_SPR_ENABLE = 1'b0;
  reg SYS_WRITE_PAT = 1'b0;
  reg SYS_WRITE_BG = 1'b0;
  reg SYS_WRITE_FONT = 1'b0;
  reg [9:0] SYS_MEM_ADDR = 10'd0;
  reg [23:0] SYS_MEM_DATA = 24'd0;

  wire SYS_CMD_READY;
  wire SYS_COMMIT_PENDING;

  reg CLK_BYTE = 1'b0;
  reg RST_BYTE = 1'b1;
  reg FRAME_ADVANCE = 1'b0;

  wire BYTE_CMD_VALID, BYTE_SET_SPRITE, BYTE_WRITE_HUD, BYTE_COMMIT;
  wire [3:0] BYTE_HUD_ROW;
  wire [3:0] BYTE_HUD_COL;
  wire [7:0] BYTE_HUD_CHAR;
  wire [1:0] BYTE_SPR_ID;
  wire signed [7:0] BYTE_SPR_X, BYTE_SPR_Y;
  wire [23:0] BYTE_SPR_COLOR;
  wire [1:0] BYTE_SPR_PATTERN;
  wire BYTE_SPR_ENABLE;
  wire BYTE_WRITE_PAT, BYTE_WRITE_BG, BYTE_WRITE_FONT;
  wire [9:0] BYTE_MEM_ADDR;
  wire [23:0] BYTE_MEM_DATA;
  wire BYTE_CMD_READY, SPR_WR, HUD_WR, PAT_WR, BG_WR, FONT_WR, SCENE_APPLY, BYTE_COMMIT_APPLIED;

  wire signed [7:0] SPR0_X, SPR0_Y, SPR1_X, SPR1_Y, SPR2_X, SPR2_Y;
  wire [23:0] SPR0_COLOR, SPR1_COLOR, SPR2_COLOR;
  wire [1:0] SPR0_PATTERN, SPR1_PATTERN, SPR2_PATTERN;
  wire SPR0_ENABLE, SPR1_ENABLE, SPR2_ENABLE;

  // 40 MHz SYS (25 ns) y 55 MHz BYTE (~18.18 ns) asíncronos.
  always #12.500 CLK_SYS  = ~CLK_SYS;
  always #9.091  CLK_BYTE = ~CLK_BYTE;

  scene_cmd_cdc dut (
      .CLK_SYS(CLK_SYS), .RST_SYS(RST_SYS),
      .SYS_CMD_VALID(SYS_CMD_VALID), .SYS_SET_SPRITE(SYS_SET_SPRITE),
      .SYS_WRITE_HUD(SYS_WRITE_HUD), .SYS_COMMIT(SYS_COMMIT),
      .SYS_HUD_ROW(SYS_HUD_ROW), .SYS_HUD_COL(SYS_HUD_COL), .SYS_HUD_CHAR(SYS_HUD_CHAR),
      .SYS_SPR_ID(SYS_SPR_ID), .SYS_SPR_X(SYS_SPR_X), .SYS_SPR_Y(SYS_SPR_Y),
      .SYS_SPR_COLOR(SYS_SPR_COLOR), .SYS_SPR_PATTERN(SYS_SPR_PATTERN),
      .SYS_SPR_ENABLE(SYS_SPR_ENABLE),
      .SYS_WRITE_PAT(SYS_WRITE_PAT), .SYS_WRITE_BG(SYS_WRITE_BG),
      .SYS_WRITE_FONT(SYS_WRITE_FONT),
      .SYS_MEM_ADDR(SYS_MEM_ADDR), .SYS_MEM_DATA(SYS_MEM_DATA),
      .SYS_CMD_READY(SYS_CMD_READY), .SYS_COMMIT_PENDING(SYS_COMMIT_PENDING),
      .CLK_BYTE(CLK_BYTE), .RST_BYTE(RST_BYTE),
      .BYTE_CMD_READY(BYTE_CMD_READY), .BYTE_COMMIT_APPLIED(BYTE_COMMIT_APPLIED),
      .BYTE_CMD_VALID(BYTE_CMD_VALID), .BYTE_SET_SPRITE(BYTE_SET_SPRITE),
      .BYTE_WRITE_HUD(BYTE_WRITE_HUD), .BYTE_COMMIT(BYTE_COMMIT),
      .BYTE_HUD_ROW(BYTE_HUD_ROW), .BYTE_HUD_COL(BYTE_HUD_COL), .BYTE_HUD_CHAR(BYTE_HUD_CHAR),
      .BYTE_SPR_ID(BYTE_SPR_ID), .BYTE_SPR_X(BYTE_SPR_X), .BYTE_SPR_Y(BYTE_SPR_Y),
      .BYTE_SPR_COLOR(BYTE_SPR_COLOR), .BYTE_SPR_PATTERN(BYTE_SPR_PATTERN),
      .BYTE_SPR_ENABLE(BYTE_SPR_ENABLE),
      .BYTE_WRITE_PAT(BYTE_WRITE_PAT), .BYTE_WRITE_BG(BYTE_WRITE_BG),
      .BYTE_WRITE_FONT(BYTE_WRITE_FONT),
      .BYTE_MEM_ADDR(BYTE_MEM_ADDR), .BYTE_MEM_DATA(BYTE_MEM_DATA)
  );

  scene_commit commit_u (
      .CLK_BYTE(CLK_BYTE), .RST_BYTE(RST_BYTE),
      .CMD_VALID(BYTE_CMD_VALID), .SET_SPRITE(BYTE_SET_SPRITE),
      .WRITE_HUD(BYTE_WRITE_HUD), .COMMIT(BYTE_COMMIT),
      .WRITE_PAT(BYTE_WRITE_PAT), .WRITE_BG(BYTE_WRITE_BG),
      .WRITE_FONT(BYTE_WRITE_FONT),
      .FRAME_ADVANCE(FRAME_ADVANCE),
      .CMD_READY(BYTE_CMD_READY), .SPR_WR(SPR_WR), .HUD_WR(HUD_WR),
      .PAT_WR(PAT_WR), .BG_WR(BG_WR), .FONT_WR(FONT_WR),
      .SCENE_APPLY(SCENE_APPLY), .COMMIT_APPLIED(BYTE_COMMIT_APPLIED)
  );

  sprite_table sprites_u (
      .CLK_BYTE(CLK_BYTE), .RST_BYTE(RST_BYTE), .SPR_WR(SPR_WR),
      .SPR_ID(BYTE_SPR_ID), .SPR_X(BYTE_SPR_X), .SPR_Y(BYTE_SPR_Y),
      .SPR_COLOR(BYTE_SPR_COLOR), .SPR_PATTERN(BYTE_SPR_PATTERN),
      .SPR_ENABLE(BYTE_SPR_ENABLE), .SPR_APPLY(SCENE_APPLY),
      .SPR0_X(SPR0_X), .SPR0_Y(SPR0_Y), .SPR0_COLOR(SPR0_COLOR),
      .SPR0_PATTERN(SPR0_PATTERN), .SPR0_ENABLE(SPR0_ENABLE),
      .SPR1_X(SPR1_X), .SPR1_Y(SPR1_Y), .SPR1_COLOR(SPR1_COLOR),
      .SPR1_PATTERN(SPR1_PATTERN), .SPR1_ENABLE(SPR1_ENABLE),
      .SPR2_X(SPR2_X), .SPR2_Y(SPR2_Y), .SPR2_COLOR(SPR2_COLOR),
      .SPR2_PATTERN(SPR2_PATTERN), .SPR2_ENABLE(SPR2_ENABLE)
  );

  task send_sys_cmd;
    input set_spr, wr_hud, do_commit;
    begin
      while (!SYS_CMD_READY) @(posedge CLK_SYS);
      @(negedge CLK_SYS);
      SYS_CMD_VALID  = 1'b1;
      SYS_SET_SPRITE = set_spr;
      SYS_WRITE_HUD  = wr_hud;
      SYS_COMMIT     = do_commit;
      @(posedge CLK_SYS);
      #1;
      SYS_CMD_VALID  = 1'b0;
      SYS_SET_SPRITE = 1'b0;
      SYS_WRITE_HUD  = 1'b0;
      SYS_COMMIT     = 1'b0;
    end
  endtask

  integer guard;
  initial begin
    // Reset bilateral.
    repeat (4) @(posedge CLK_SYS);
    if (SYS_CMD_READY !== 1'b0 || SYS_COMMIT_PENDING !== 1'b0 || BYTE_CMD_VALID !== 1'b0) begin
      $display("FAIL: estado de reset inesperado");
      $fatal(1);
    end

    @(negedge CLK_SYS);  RST_SYS  = 1'b0;
    @(posedge CLK_BYTE); RST_BYTE = 1'b0;
    repeat (3) @(posedge CLK_SYS);

    // 1. SET_SPRITE sobre sprite 1.
    SYS_SPR_ID      = 2'd1;
    SYS_SPR_X       = -8'sd4;
    SYS_SPR_Y       = 8'sd33;
    SYS_SPR_COLOR   = 24'h12ab34;
    SYS_SPR_PATTERN = 2'd2;
    SYS_SPR_ENABLE  = 1'b1;
    send_sys_cmd(1'b1, 1'b0, 1'b0);

    // Esperar a que regrese el ACK.
    guard = 0;
    while (!SYS_CMD_READY && guard < 20) begin
      @(posedge CLK_SYS);
      guard = guard + 1;
    end
    if (!SYS_CMD_READY) begin
      $display("FAIL: timeout esperando ACK de SET_SPRITE");
      $fatal(1);
    end
    // Antes de COMMIT no debe haber cambiado el banco visible.
    if (SPR1_X === -8'sd4) begin
      $display("FAIL: sprite visible cambió antes de COMMIT");
      $fatal(1);
    end

    // 2. COMMIT: debe activar SYS_COMMIT_PENDING hasta FRAME_ADVANCE.
    send_sys_cmd(1'b0, 1'b0, 1'b1);
    repeat (6) @(posedge CLK_SYS);
    if (SYS_COMMIT_PENDING !== 1'b1) begin
      $display("FAIL: SYS_COMMIT_PENDING no subió tras COMMIT");
      $fatal(1);
    end

    // Pulso de FRAME_ADVANCE en CLK_BYTE.
    @(posedge CLK_BYTE);
    FRAME_ADVANCE = 1'b1;
    @(negedge CLK_BYTE);
    @(posedge CLK_BYTE);
    FRAME_ADVANCE = 1'b0;

    // Esperar a que SYS_COMMIT_PENDING baje en CLK_SYS.
    guard = 0;
    while (SYS_COMMIT_PENDING && guard < 20) begin
      @(posedge CLK_SYS);
      guard = guard + 1;
    end
    if (SYS_COMMIT_PENDING !== 1'b0) begin
      $display("FAIL: SYS_COMMIT_PENDING no bajó tras FRAME_ADVANCE");
      $fatal(1);
    end
    if (SPR1_X !== -8'sd4 || SPR1_Y !== 8'sd33 || SPR1_COLOR !== 24'h12ab34 ||
        SPR1_PATTERN !== 2'd2 || SPR1_ENABLE !== 1'b1) begin
      $display("FAIL: sprite 1 no se publicó correctamente (%0d,%0d,%h)", SPR1_X, SPR1_Y, SPR1_COLOR);
      $fatal(1);
    end

    // 3. WRITE_BG a través del CDC: debe llegar con dirección/dato sin activar COMMIT_PENDING.
    while (!SYS_CMD_READY) @(posedge CLK_SYS);
    @(negedge CLK_SYS);
    SYS_CMD_VALID  = 1'b1;
    SYS_WRITE_BG   = 1'b1;
    SYS_MEM_ADDR   = 10'd321;
    SYS_MEM_DATA   = 24'h0a2a18;
    @(posedge CLK_SYS);
    #1;
    SYS_CMD_VALID  = 1'b0;
    SYS_WRITE_BG   = 1'b0;
    guard = 0;
    while (!BG_WR && guard < 30) begin
      @(negedge CLK_BYTE);
      guard = guard + 1;
    end
    if (!BG_WR || BYTE_MEM_ADDR !== 10'd321 || BYTE_MEM_DATA !== 24'h0a2a18 || SYS_COMMIT_PENDING !== 1'b0) begin
      $display("FAIL: WRITE_BG CDC incorrecto (BG_WR=%b addr=%0d data=%06h pend=%b)",
               BG_WR, BYTE_MEM_ADDR, BYTE_MEM_DATA, SYS_COMMIT_PENDING);
      $fatal(1);
    end

    $display("PASS scene_cmd_cdc: CDC 40MHz->55MHz, SET_SPRITE, COMMIT, FRAME_ADVANCE y WRITE_BG");
    $finish;
  end
endmodule
