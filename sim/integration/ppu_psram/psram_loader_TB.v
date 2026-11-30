`timescale 1ns/1ps
module psram_loader_TB;
  reg clk = 0, reset = 1, enable = 0, corrupt = 0;
  always #12.5 clk = !clk;
  wire cyc, we, verified, valid, fault;
  wire [19:0] adr;
  wire [31:0] dat_w;
  localparam integer BASE = 20'hf0000, SIZE = 64800;
  reg [31:0] memory [0:SIZE-1];
  integer writes = 0, reads = 0;
  reg [2:0] delay_close = 0;
  wire idle = delay_close == 0;
  wire ack = cyc && idle;
  wire [31:0] dat_r = memory[adr-BASE] ^ (corrupt ? 32'h00010000 : 32'h0);

  ppu_psram_loader dut (
    .CLK_SYS(clk), .RST_SYS(reset), .MEM_READY(!reset), .MEM_IDLE(idle),
    .SCANOUT_ENABLE(enable), .WB_CYC(cyc), .WB_WE(we), .WB_ADR(adr),
    .WB_DAT_W(dat_w), .WB_ACK(ack), .WB_ERR(1'b0), .WB_DAT_R(dat_r),
    .VERIFIED(verified), .FAULT(fault), .FB_VALID(valid)
  );

  function [15:0] pixel(input integer x, y);
    integer j, l, h, r, g, b;
    begin
      j = x / 2;
      l = y % 64;
      h = y / 64;
      g = l;
      case (x)
        0: begin r = 31; b = h; end
        1: begin r = h; b = 31; end
        358: begin r = 0; b = 16+h; end
        359: begin r = 16+h; b = 0; end
        default: if (x % 2) begin
          r = 31-((j%32)^h); g = 63-l; b = 27-j/16;
        end else begin
          r = (j%32)^h; b = 4+j/16;
        end
      endcase
      pixel = (r<<11) | (g<<5) | b;
    end
  endfunction

  integer x, y;
  always @(posedge clk) begin
    if (reset) begin
      writes <= 0;
      reads <= 0;
      delay_close <= 0;
    end else begin
      if (!idle) begin
        if (cyc || (verified && !fault)) $fatal(1, "No esperó cierre físico");
        delay_close <= delay_close - 1'b1;
      end else if (ack) begin
        delay_close <= 3;
        if (we) begin
          if (writes >= SIZE || adr != BASE+writes) $fatal(1, "Escritura fuera de orden");
          x = 2*(writes % 180);
          y = writes / 180;
          if (dat_w !== {pixel(x+1,y), pixel(x,y)}) $fatal(1, "Patrón incorrecto x=%0d y=%0d", x, y);
          memory[writes] <= dat_w;
          writes <= writes + 1;
        end else begin
          if (writes != SIZE || reads >= SIZE || adr != BASE+reads)
            $fatal(1, "Lectura fuera de orden");
          reads <= reads + 1;
        end
      end
      if (valid && (writes != SIZE || reads != SIZE || !idle))
        $fatal(1, "Publicación parcial");
    end
  end

  task restart;
    begin
      @(negedge clk);
      reset = 1;
      repeat (3) @(negedge clk);
      reset = 0;
    end
  endtask

  initial begin
    restart();
    wait (writes == 87 && !idle);
    restart();
    wait (verified);
    repeat (4) @(negedge clk);
    if (valid || fault || writes != SIZE || reads != SIZE) $fatal(1, "Modo diagnóstico");
    enable = 1;
    @(negedge clk);
    if (!valid) $fatal(1, "Framebuffer completo no publicado");
    restart();
    wait (reads == 99 && !idle);
    @(negedge clk);
    corrupt = 1;
    wait (fault);
    repeat (8) @(negedge clk);
    if (valid || verified || cyc) $fatal(1, "Cuadro corrupto publicado");
    $display("PASS cargador: 64 800 palabras, orden RGB565, cierre, rearme y rechazo de corrupción");
    $finish;
  end
  initial #30000000 $fatal(1, "Timeout del cargador");
endmodule
