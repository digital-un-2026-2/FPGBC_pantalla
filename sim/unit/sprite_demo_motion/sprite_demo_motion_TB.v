`timescale 1ns / 1ps

module sprite_demo_motion_TB;
  reg clk = 0;
  always #5 clk = !clk;
  reg rst = 1, frame_advance = 0;
  wire valid, ready, set_sprite, commit, spr_wr, applied;
  wire signed [7:0] x;
  integer writes = 0;

  sprite_demo_motion motion (
      .CLK_BYTE(clk), .RST_BYTE(rst), .FRAME_ADVANCE(frame_advance),
      .CMD_READY(ready), .CMD_VALID(valid), .SET_SPRITE(set_sprite), .COMMIT(commit),
      .SPR_ID(), .SPR_X(x), .SPR_Y(), .SPR_COLOR(), .SPR_PATTERN(), .SPR_ENABLE()
  );
  scene_commit controller (
      .CLK_BYTE(clk), .RST_BYTE(rst), .FRAME_ADVANCE(frame_advance),
      .CMD_VALID(valid), .SET_SPRITE(set_sprite), .WRITE_HUD(1'b0), .COMMIT(commit),
      .WRITE_PAT(1'b0), .WRITE_BG(1'b0), .WRITE_FONT(1'b0),
      .CMD_READY(ready), .SPR_WR(spr_wr), .HUD_WR(),
      .PAT_WR(), .BG_WR(), .FONT_WR(),
      .SCENE_APPLY(), .COMMIT_APPLIED(applied)
  );

  always @(negedge clk) begin
    if (rst) writes = 0;
    else if (spr_wr) begin
      writes = writes + 1;
      if (x !== 8'(12 + writes % 37))
        $fatal(1, "Paso %0d: posición de invasor incorrecta: %0d", writes, x);
    end
  end

  task automatic check_frames;
    for (integer frame = 1; frame <= 4 * 38; frame = frame + 1) begin
      repeat (5) @(posedge clk);
      if (writes != frame / 4) $fatal(1, "Cuadro %0d: escrituras=%0d", frame, writes);
      frame_advance = 1;
      @(negedge clk);
      #1;
      if (applied !== (frame % 4 == 0)) $fatal(1, "Cuadro %0d: COMMIT incorrecto", frame);
      frame_advance = 0;
    end
  endtask

  initial begin
    if ($test$plusargs("waves")) begin
      $dumpfile("sprite_demo_motion_TB.fst");
      $dumpvars(0, sprite_demo_motion_TB);
    end
    @(posedge clk);
    @(posedge clk);
    rst = 0;
    check_frames();
    @(posedge clk);
    rst = 1;
    @(posedge clk);
    rst = 0;
    check_frames();
    $display("PASS movimiento: un paso cada cuatro cuadros, vuelta al inicio y reset");
    $finish;
  end
endmodule
