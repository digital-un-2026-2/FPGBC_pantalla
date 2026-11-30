`timescale 1ns/1ps
// Modelo digital de interfaz: CA x8, datos DDR y RWDS. No modela retención.
module psram_core_TB;
  reg sys_clk = 0, sys2x_clk = 0, reset_request = 0;
  always #12.5 sys_clk = !sys_clk;
  always #6.25 sys2x_clk = !sys2x_clk;

  reg wb_cyc = 0, wb_stb = 0;
  wire wb_ack;
  reg wb_we = 0;
  reg [29:0] wb_adr = 0;
  reg [2:0] wb_cti = 0;
  wire [31:0] wb_dat_r;
  reg run_video = 0, clk_byte = 0;
  always #9.090909 clk_byte = !clk_byte;
  wire reader_cyc, reader_stb, reader_we;
  wire [29:0] reader_adr;
  wire [2:0] reader_cti;
  wire pix_valid, pix_ready, vid_req, vid_line_rdy, vid_rd, burst_start;
  wire [15:0] pix_rgb565, vid_word;
  wire [15:0] byte_max, byte_wrap, byte_errors, payload_errors;
  wire [31:0] frames;
  wire ready, idle, cs_fault;
  wire [15:0] cs_max, cs_min_high;
  wire [7:0] dq;
  wire [0:0] ck, ck_n, cs_n, reset_n, rwds;

  psram_under_test dut (
    .sys_clk(sys_clk), .sys2x_clk(sys2x_clk), .reset_request(reset_request),
    .O_psram_ck(ck), .O_psram_ck_n(ck_n), .O_psram_cs_n(cs_n),
    .O_psram_reset_n(reset_n), .IO_psram_dq(dq), .IO_psram_rwds(rwds),
    .wb_adr(run_video ? reader_adr : wb_adr), .wb_dat_w(32'hfa78519c), .wb_dat_r(wb_dat_r),
    .wb_sel(4'b1111), .wb_we(run_video ? reader_we : wb_we),
    .wb_cyc(run_video ? reader_cyc : wb_cyc), .wb_stb(run_video ? reader_stb : wb_stb),
    .wb_ack(wb_ack), .wb_cti(run_video ? reader_cti : wb_cti), .wb_bte(2'b00),
    .ready(ready), .idle(idle), .cs_fault(cs_fault), .cs_max(cs_max),
    .cs_min_high(cs_min_high)
  );

  localparam [29:0] BASE = 30'h000f0000;
  ppu_framebuffer_reader #(.FB_BASE(32'h003c0000)) reader (
    .CLK_SYS(sys_clk), .RST_SYS(!run_video), .CLK_BYTE(clk_byte), .RST_BYTE(!run_video),
    .WB_CYC(reader_cyc), .WB_STB(reader_stb), .WB_ADR(reader_adr), .WB_WE(reader_we),
    .WB_CTI(reader_cti), .WB_ACK(wb_ack && run_video), .WB_ERR(cs_fault), .WB_DAT_R(wb_dat_r),
    .PIX_VALID(pix_valid), .PIX_READY(pix_ready), .PIX_RGB565(pix_rgb565)
  );
  ppu_video_source video (
    .CLK_BYTE(clk_byte), .RST_BYTE(!run_video), .INIT_DONE(run_video),
    .PIX_VALID(pix_valid), .PIX_RGB565(pix_rgb565), .PIX_READY(pix_ready),
    .VID_WORD(vid_word), .VID_REQ(vid_req), .VID_LINE_RDY(vid_line_rdy), .VID_RD(vid_rd)
  );
  mipi_tx tx (
    .CLK_BYTE(clk_byte), .RST_BYTE(!run_video), .INIT_REQ(1'b0),
    .INIT_BYTE(8'b0), .INIT_LAST(1'b0), .READY(1'b1), .LOCK(1'b1),
    .VID_REQ(vid_req), .VID_LINE_RDY(vid_line_rdy), .VID_WORD(vid_word),
    .VID_RD(vid_rd), .BURST_START(burst_start)
  );
  ppu_psram_metrics metrics (
    .CLK_BYTE(clk_byte), .RST_BYTE(!run_video), .BURST_START(burst_start), .VID_RD(vid_rd),
    .BYTE_MAX(byte_max), .BYTE_WRAP(byte_wrap), .BYTE_ERRORS(byte_errors),
    .PAYLOAD_ERRORS(payload_errors), .FRAMES(frames)
  );
  reg [47:0] ca;
  reg [7:0] data_out;
  reg strobe, output_data;
  reg [31:0] written = 0;
  integer byte_offset, edge_number, selections = 0;
  integer cs_started, longest = 0;
  assign dq[7:0] = !cs_n[0] && output_data ? data_out : 8'bz;
  assign rwds[0] = !cs_n[0] && (edge_number < 7 || ca[47]) ? strobe : 1'bz;

  function [31:0] contents(input [29:0] address);
    contents = 32'h8c51f072 ^ {address[11:0], address[19:0]};
    if (address == BASE) contents = written;
  endfunction

  integer pixel_index = 0, period_sys = 0, sys_max = 0, line_acks = 0;
  reg [31:0] expected_pair;
  always @(negedge clk_byte) if (run_video && pix_valid && pix_ready) begin
    expected_pair = contents(BASE + (pixel_index >> 1));
    if (pix_rgb565 !== ((pixel_index & 1) ? expected_pair[31:16] : expected_pair[15:0]))
      $fatal(1, "Píxel de framebuffer incorrecto: %0d", pixel_index);
    pixel_index = pixel_index == 129599 ? 0 : pixel_index + 1;
  end
  always @(posedge sys_clk) begin
    if (!run_video || !reader_cyc) period_sys = 0;
    else begin
      period_sys = period_sys + 1;
      if (wb_ack) begin
        if (line_acks == 179) begin
          if (period_sys > sys_max) sys_max = period_sys;
          line_acks = 0;
        end else line_acks = line_acks + 1;
      end
    end
  end

  function [7:0] bus_byte(input integer offset);
    reg [31:0] word_value;
    begin
      word_value = contents(offset >> 2);
      bus_byte = word_value >> (8 * (3 - (offset & 3)));
    end
  endfunction

  always @(negedge cs_n[0]) if (reset_n[0]) begin
    cs_started = $time;
    selections = selections + 1;
    edge_number = 0;
    byte_offset = 0;
    strobe = 1;
    output_data = 0;
    ca = 0;
  end
  always @(posedge cs_n[0]) begin
    if (selections && $time - cs_started > longest) longest = $time - cs_started;
    output_data = 0;
  end

  always @(ck[0]) if (!cs_n[0] && reset_n[0]) begin
    if (edge_number < 6) begin
      ca = {ca[39:0], dq[7:0]};
      if (edge_number == 5) begin
        if (ca[46:45] !== 2'b01) $fatal(1, "CA no lineal: %h", ca);
        byte_offset = {ca[44:16], ca[2:0]} << 1;
        strobe = 0;
      end
    end
    // Seis flancos de CA; latencia fija x2 de 7 CK desde un CK
    // antes del último flanco de CA, según el contrato del modelo.
    if (edge_number >= 32) begin
      if (byte_offset >= 32'h00400000) $fatal(1, "Lectura especulativa fuera del canal");
      if (ca[47]) begin
        #2;
        data_out = bus_byte(byte_offset);
        output_data = 1;
        strobe = !strobe;
      end else if (byte_offset >= (BASE << 2) && byte_offset < ((BASE+1) << 2)) begin
        if (rwds[0] !== 0) $fatal(1, "Máscara incorrecta @%h", byte_offset);
        written = {written[23:0], dq[7:0]};
      end
      byte_offset = byte_offset + 1;
    end
    edge_number = edge_number + 1;
  end

  task launch(input write_access);
    begin
      wait (idle);
      @(negedge sys_clk);
      wb_adr = BASE;
      wb_we = write_access;
      wb_cti = 0;
      wb_stb = 1;
      wb_cyc = 1;
    end
  endtask

  task finish_beat;
    begin
      @(negedge sys_clk);
      wb_cyc = 0;
      wb_stb = 0;
    end
  endtask

  integer beat, start_time, duration, selects_before;
  reg guarded = 0;
  initial begin
    guarded = $test$plusargs("guarded");
    if ($test$plusargs("waves")) begin
      $dumpfile("psram_core.vcd");
      $dumpvars(0, psram_core_TB);
    end
    #1 reset_request = 1;
    repeat (8) @(negedge sys_clk);
    reset_request = 0;
    launch(1);
    do @(posedge sys_clk); while (!wb_ack);
    finish_beat();
    launch(0);
    do @(posedge sys_clk); while (!wb_ack);
    if (wb_dat_r !== 32'hfa78519c) $fatal(1, "Lectura clásica: %h (DQ capturó %h)", wb_dat_r, written);
    finish_beat();
    $display("PASS escritura y relectura x8");

    // Abortar después de aceptación nativa y de selección del dado, sin ACK.
    launch(0);
    wb_adr = BASE + 180;
    @(negedge cs_n[0]);
    if (wb_ack) $fatal(1, "El reset de prueba debe preceder la respuesta");
    #100 reset_request = 1;
    #1;
    if (!cs_n[0] || reset_n[0]) $fatal(1, "No se aislaron los pads durante reset");
    finish_beat();
    repeat (20) begin
      @(posedge sys_clk);
      if (wb_ack) $fatal(1, "ACK antiguo durante reset");
    end
    @(negedge sys_clk);
    reset_request = 0;
    wait (idle);
    repeat (5) begin
      @(posedge sys_clk);
      if (wb_ack) $fatal(1, "ACK antiguo al liberar reset");
    end
    launch(0);
    do @(posedge sys_clk); while (!wb_ack);
    if (wb_dat_r !== contents(BASE)) $fatal(1, "Primera palabra incorrecta tras reset");
    finish_beat();
    $display("PASS reset con lectura aceptada y recuperación desde base");

    launch(0);
    wb_cti = 3'b010;
    start_time = $time;
    selects_before = selections;
    beat = 0;
    while (beat < 180 && !cs_fault) begin
      @(posedge sys_clk);
      if (wb_ack && !cs_fault) begin
        if (wb_dat_r !== contents(wb_adr))
          $fatal(1, "Dato beat %0d adr=%h: %h, esperado %h", beat, wb_adr, wb_dat_r, contents(wb_adr));
        beat = beat + 1;
        duration = $time - start_time;
        @(negedge sys_clk);
        wb_adr = wb_adr + 1;
        if (beat == 179) wb_cti = 3'b111;
        if (beat == 180) begin wb_cyc = 0; wb_stb = 0; end
      end
    end
    if (guarded) begin
      if (!cs_fault || !cs_n[0] || beat == 180) $fatal(1, "La guarda no cortó la línea");
      $display("CORTE CS#: %0d ACK/180, máximo CS#=%0d ciclos sys2x", beat, cs_max);
    end else begin
      wait (idle);
      if (cs_fault || selections - selects_before != 1 || duration > 35725)
        $fatal(1, "Ráfaga: duración=%0d ns selecciones=%0d", duration, selections - selects_before);
      $display("MODELO sin guarda: 180 ACK, W=%0d ciclos sys, CS# bajo=%0d ns, selecciones=1",
               (duration + 12) / 25, longest);
    end
    if ($test$plusargs("video")) begin
      @(negedge sys_clk);
      run_video = 1;
      wait (frames == 2);
      if (cs_fault || sys_max > 1429 || byte_max != 1166 || byte_wrap != 1166 ||
          byte_errors != 0 || payload_errors != 0)
        $fatal(1, "Régimen DSI: W=%0d max=%0d cruce=%0d error=%0d payload=%0d",
               sys_max, byte_max, byte_wrap, byte_errors, payload_errors);
      $display("MODELO PSRAM→DSI: %0d cuadros, W_max=%0d, byte_max=%0d, 727→728=%0d",
               frames, sys_max, byte_max, byte_wrap);
    end
    $finish;
  end
  initial begin
    if ($test$plusargs("video")) #50000000;
    else #1000000;
    $fatal(1, "Timeout de simulación");
  end
endmodule
