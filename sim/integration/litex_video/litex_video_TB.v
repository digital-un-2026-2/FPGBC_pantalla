`timescale 1ns / 1ps
// VTG + fuente LiteX (framebuffer Wishbone o barras) + VideoMIPIDSILink.
// Comprueba en ↓CLK_BYTE la cadencia del enlace (1166 ciclos por ráfaga,
// 743 por cuadro), el número de lecturas por línea y el payload RGB888
// contra la memoria o el patrón, con esperas variables en Wishbone.
module litex_video_TB #(
    parameter integer FRAMEBUFFER = 1  // 0: barras 720×720 sin memoria.
);
  localparam integer C_LINE = 1166, FRAME_LINES = 743;
  localparam integer SCALE = FRAMEBUFFER ? 2 : 1;
  localparam integer SRC_WIDTH = 720 / SCALE;
  localparam [29:0] BASE_WORD = 30'h100f_0000;  // 0x403C0000 en palabras.
  localparam integer FB_WORDS = 360 * 360 / 2;

  reg sys_clk = 0, byte_clk = 0;
  reg sys_rst = 1, byte_rst = 1;
  reg init_done = 0, dma_enable = 0;
  always #12.5 sys_clk = !sys_clk;
  initial begin
    #3.7;
    forever #(1000.0 / 110.0) byte_clk = !byte_clk;
  end

  wire [29:0] wb_adr;
  wire [3:0] wb_sel;
  wire wb_cyc, wb_stb, wb_we, underflow;
  reg wb_ack = 0;
  reg [31:0] wb_dat_r = 0;
  wire sink_valid, sink_ready, sink_de, sink_vsync;
  wire vid_req, vid_line_rdy, vid_rd, burst_start;
  wire [15:0] vid_word;
  wire [7:0] hs_byte0, hs_byte1;
  wire [9:0] dut_period;  // NEXT_PERIOD de frame_timing dentro del transmisor.

  generate
    if (FRAMEBUFFER) begin : fb
      litex_video_under_test dut (
          .sys_clk(sys_clk), .sys_rst(sys_rst),
          .mipi_byte_clk(byte_clk), .mipi_byte_rst(byte_rst),
          .init_done(init_done), .dma_enable(dma_enable),
          .wb_adr(wb_adr), .wb_dat_r(wb_dat_r), .wb_sel(wb_sel), .wb_cyc(wb_cyc),
          .wb_stb(wb_stb), .wb_ack(wb_ack), .wb_we(wb_we), .wb_err(1'b0),
          .underflow(underflow),
          .sink_valid(sink_valid), .sink_ready(sink_ready), .sink_de(sink_de),
          .sink_vsync(sink_vsync),
          .vid_req(vid_req), .vid_line_rdy(vid_line_rdy), .vid_rd(vid_rd), .vid_word(vid_word),
          .hs_byte0(hs_byte0), .hs_byte1(hs_byte1), .burst_start(burst_start)
      );
      assign dut_period = dut.dsi_tx.link.timing.NEXT_PERIOD;
    end else begin : bars
      litex_video_under_test dut (
          .sys_clk(sys_clk), .sys_rst(sys_rst),
          .mipi_byte_clk(byte_clk), .mipi_byte_rst(byte_rst), .init_done(init_done),
          .sink_valid(sink_valid), .sink_ready(sink_ready), .sink_de(sink_de),
          .sink_vsync(sink_vsync),
          .vid_req(vid_req), .vid_line_rdy(vid_line_rdy), .vid_rd(vid_rd), .vid_word(vid_word),
          .hs_byte0(hs_byte0), .hs_byte1(hs_byte1), .burst_start(burst_start)
      );
      assign dut_period = dut.dsi_tx.link.timing.NEXT_PERIOD;
      assign {wb_adr, wb_sel, wb_cyc, wb_stb, wb_we, underflow} = 0;
    end
  endgenerate

  // Memoria Wishbone: mismo patrón que ppu_framebuffer_memory, esperas
  // pseudoaleatorias de 0 a 7 ciclos y una pausa larga cada 997 palabras.
  function automatic [15:0] pixel(input integer idx);
    case (idx)
      0: pixel = 16'hf800;
      1: pixel = 16'h001f;
      default: pixel = 16'((idx * 1831) ^ (idx >> 3) ^ ((idx / 360) * 3167));
    endcase
  endfunction

  integer wait_left = 0, served = 0;
  reg [15:0] lfsr = 16'hace1;
  always @(posedge sys_clk) begin
    wb_ack <= 0;
    lfsr <= {lfsr[14:0], lfsr[15] ^ lfsr[13] ^ lfsr[12] ^ lfsr[10]};
    if (wb_cyc && wb_stb && !wb_ack) begin
      if (wb_we || wb_sel !== 4'hf) $fatal(1, "El DMA de vídeo sólo debe leer palabras completas");
      if (wb_adr < BASE_WORD || wb_adr >= BASE_WORD + FB_WORDS)
        $fatal(1, "Lectura fuera del framebuffer: %h", wb_adr);
      if (wait_left == 0) begin
        wb_ack <= 1;
        wb_dat_r <= {pixel(2 * int'(wb_adr - BASE_WORD) + 1), pixel(2 * int'(wb_adr - BASE_WORD))};
        served = served + 1;
        wait_left = (served % 997 == 0) ? 400 : int'(lfsr[2:0]);
      end else wait_left = wait_left - 1;
    end
  end

  // Referencia por coordenada física: byte k de la línea de salida.
  function automatic [7:0] out_byte(input integer y_out, input integer k);
    integer x, xs, ys, c, bar;
    reg [15:0] p;
    reg [23:0] rgb;
    x = k / 3;
    c = k % 3;
    if (FRAMEBUFFER) begin
      xs = x / SCALE;
      ys = y_out / SCALE;
      p = pixel(360 * ys + xs);
      // VideoFrameBuffer amplía RGB565 rellenando con ceros.
      rgb = {p[15:11], 3'b000, p[10:5], 2'b00, p[4:0], 3'b000};
    end else begin
      bar = x / 90;
      case (bar)
        0: rgb = 24'hffffff; 1: rgb = 24'hffff00; 2: rgb = 24'h00ffff; 3: rgb = 24'h00ff00;
        4: rgb = 24'hff00ff; 5: rgb = 24'hff0000; 6: rgb = 24'h0000ff; default: rgb = 24'h000000;
      endcase
    end
    case (c)
      0: out_byte = rgb[23:16];
      1: out_byte = rgb[15:8];
      default: out_byte = rgb[7:0];
    endcase
  endfunction

  integer tick = 0, last_start = 0, starts = 0, period = -1, words = 0, frames_ok = 0;
  integer frames_wanted, underflow_cycles = 0;
  reg active = 0;
  reg [15:0] expected;
  always @(negedge byte_clk) begin
    tick = tick + 1;
    if (underflow === 1'b1) underflow_cycles = underflow_cycles + 1;
    if (!byte_rst) begin
      if (burst_start) begin
        if (words != (active ? 1080 : 0))
          $fatal(1, "Ráfaga %0d: %0d lecturas, se esperaban %0d", starts - 1, words,
                 active ? 1080 : 0);
        if (starts > 0 && period == FRAME_LINES - 1) begin
          frames_ok = frames_ok + 1;
          $display("Cuadro %0d verificado (t=%0t)", frames_ok, $time);
          if (frames_ok == frames_wanted) begin
            if (FRAMEBUFFER) $write("PASS litex_video framebuffer");
            else $write("PASS litex_video colorbars");
            $display(": %0d cuadros, cadencia %0d, underflow DMA %0d ciclos",
                     frames_ok, C_LINE, underflow_cycles);
            $finish;
          end
        end
        period = starts % FRAME_LINES;
        active = period >= 8 && period < 728;
        if (dut_period !== 10'(period))
          $fatal(1, "Periodo del enlace %0d, se esperaba %0d", dut_period, period);
        if (starts > 0 && tick - last_start != C_LINE)
          $fatal(1, "Cadencia irregular en ráfaga %0d: %0d ciclos", starts, tick - last_start);
        starts = starts + 1;
        last_start = tick;
        words = 0;
      end
      if (vid_rd) begin
        if (!active || words >= 1080)
          $fatal(1, "Lectura VID en ráfaga corta o excedente (periodo %0d)", period);
        expected = {out_byte(period - 8, 2 * words + 1), out_byte(period - 8, 2 * words)};
        if (vid_word !== expected)
          $fatal(1, "Línea %0d, palabra %0d: %h != %h", period - 8, words, vid_word, expected);
        words = words + 1;
        #0.001;
        if ({hs_byte1, hs_byte0} !== expected)
          $fatal(1, "PHY_IF no capturó el payload RGB");
      end
    end
  end

  // +progress_ns=N: estado periódico para localizar bloqueos sin ondas.
  integer accepted = 0, progress_ns;
  always @(posedge byte_clk) if (sink_valid && sink_ready && sink_de) accepted = accepted + 1;
  initial if ($value$plusargs("progress_ns=%d", progress_ns))
    forever begin
      #(progress_ns);
      $display("t=%0t ráfagas=%0d periodo=%0d píxeles=%0d servidas=%0d vid_req=%b sink v/r/de=%b%b%b",
               $time, starts, dut_period, accepted, served, vid_req, sink_valid, sink_ready, sink_de);
      $fflush();
    end

  initial begin
    if (!$value$plusargs("frames=%d", frames_wanted)) frames_wanted = 2;
    if ($test$plusargs("waves")) begin
      $dumpfile("litex_video_TB.fst");
      $dumpvars(0, litex_video_TB);
    end
    #100;
    @(posedge sys_clk) sys_rst = 0;
    @(posedge byte_clk) byte_rst = 0;
    repeat (50) @(posedge byte_clk);
    init_done = 1;
    repeat (20) @(posedge sys_clk);
    dma_enable = 1;
    // Vigilancia global: N cuadros + descarte inicial del VideoFrameBuffer.
    #((frames_wanted + 2) * 16_000_000.0);
    $fatal(1, "Tiempo agotado: %0d ráfagas, %0d cuadros", starts, frames_ok);
  end
endmodule
