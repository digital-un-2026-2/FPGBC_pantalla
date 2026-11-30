`timescale 1ns/1ps
// Modelo digital de interfaz: CA x8, datos DDR y RWDS. No modela retención.
module psram_core_TB #(parameter integer SEG_WORDS = 20);
  reg sys_clk = 0, sys2x_clk = 0, reset_request = 0;
  integer phy_phase_ps, byte_phase_ps;
  always #12.5 sys_clk = !sys_clk;
  initial begin
    if ($value$plusargs("phy_phase_ps=%d", phy_phase_ps)) #(phy_phase_ps / 1000.0);
    forever #6.25 sys2x_clk = !sys2x_clk;
  end

  reg wb_cyc = 0, wb_stb = 0;
  wire wb_ack;
  reg wb_we = 0;
  reg [29:0] wb_adr = 0;
  reg [2:0] wb_cti = 0;
  wire [31:0] wb_dat_r;
  reg run_video = 0, clk_byte = 0;
  initial begin
    if ($value$plusargs("byte_phase_ps=%d", byte_phase_ps)) #(byte_phase_ps / 1000.0);
    forever #9.090909 clk_byte = !clk_byte;
  end
  wire reader_cyc, reader_stb, reader_we;
  wire [29:0] reader_adr;
  wire [2:0] reader_cti;
  wire pix_valid, pix_ready, vid_req, vid_line_rdy, vid_rd, burst_start;
  wire video_pix_ready;
  reg hold_pixels = 0;
  assign pix_ready = video_pix_ready && !hold_pixels;
  wire [15:0] pix_rgb565, vid_word;
  wire [15:0] byte_max, byte_wrap, byte_errors, payload_errors;
  wire [31:0] frames;
  wire ready, idle, cs_fault;
  wire cut, rst_sys, accept_read, core_idle, core_read_active, rx_last, high_ok_sys;
  wire [15:0] cs_max, cs_min_high;
  wire [7:0] dq;
  wire [0:0] ck, ck_n, cs_n, reset_n, rwds;
  reg use_segment = 0, hold_high = 0, illegal = 0, hold_rx = 0;
  reg rx_deferred = 0, accept_delayed_last = 0;
  wire segment_cyc, segment_last, segment_ack, segment_err;
  wire [1:0] segment_fault;
  wire logical_cyc = run_video ? reader_cyc : wb_cyc;
  wire logical_stb = run_video ? reader_stb : wb_stb;
  wire [29:0] logical_adr = run_video ? reader_adr : wb_adr;
  wire [2:0] logical_cti = run_video ? reader_cti : wb_cti;
  wire logical_ack = use_segment ? segment_ack : wb_ack;
  wire raw_cyc = use_segment ? segment_cyc : logical_cyc;
  wire raw_stb = use_segment ? segment_cyc : logical_stb;
  wire video_reset = !run_video || cut || rst_sys;

  always @(posedge sys_clk)
    if (rst_sys) rx_deferred <= 0;
    else if (hold_rx && rx_last) rx_deferred <= 1;
    else if (accept_delayed_last) rx_deferred <= 0;

  ppu_psram_segmenter #(.SEG_WORDS(SEG_WORDS)) segmenter (
    .CLK_SYS(sys_clk), .RST_SYS(rst_sys), .ENABLE(use_segment && ready && !cut),
    .WB_CYC(logical_cyc), .WB_STB(logical_stb), .WB_LEGAL(!illegal),
    .WB_ACK(segment_ack), .WB_ERR(segment_err), .RAW_CYC(segment_cyc),
    .RAW_LAST(segment_last), .RAW_ACK(wb_ack), .ACCEPT_READ(accept_read),
    .CORE_IDLE(core_idle), .CORE_READ_ACTIVE(core_read_active), .MEM_IDLE(idle),
    .HIGH_OK_SYS(high_ok_sys && !hold_high),
    .RX_LAST((rx_last && !hold_rx) || (accept_delayed_last && rx_deferred)),
    .FAULT(segment_fault)
  );

  psram_under_test dut (
    .sys_clk(sys_clk), .sys2x_clk(sys2x_clk), .reset_request(reset_request),
    .O_psram_ck(ck), .O_psram_ck_n(ck_n), .O_psram_cs_n(cs_n),
    .O_psram_reset_n(reset_n), .IO_psram_dq(dq), .IO_psram_rwds(rwds),
    .wb_adr(logical_adr), .wb_dat_w(32'hfa78519c), .wb_dat_r(wb_dat_r),
    .wb_sel(4'b1111), .wb_we(run_video ? reader_we : wb_we),
    .wb_cyc(raw_cyc), .wb_stb(raw_stb),
    .wb_ack(wb_ack), .wb_cti(use_segment && segment_last ? 3'b111 : logical_cti), .wb_bte(2'b00),
    .ready(ready), .idle(idle), .cs_fault(cs_fault), .cs_max(cs_max),
    .cs_min_high(cs_min_high), .cut(cut), .rst_sys(rst_sys),
    .accept_read(accept_read), .core_idle(core_idle), .core_read_active(core_read_active),
    .rx_last(rx_last), .high_ok_sys(high_ok_sys)
  );

  localparam [29:0] BASE = 30'h000f0000;
  reg [29:0] test_base = BASE;
  ppu_framebuffer_reader #(.FB_BASE(32'h003c0000)) reader (
    .CLK_SYS(sys_clk), .RST_SYS(video_reset), .CLK_BYTE(clk_byte), .RST_BYTE(video_reset),
    .WB_CYC(reader_cyc), .WB_STB(reader_stb), .WB_ADR(reader_adr), .WB_WE(reader_we),
    .WB_CTI(reader_cti), .WB_ACK(logical_ack && run_video),
    .WB_ERR(segment_err || cs_fault), .WB_DAT_R(wb_dat_r),
    .PIX_VALID(pix_valid), .PIX_READY(pix_ready), .PIX_RGB565(pix_rgb565)
  );
  ppu_video_source video (
    .CLK_BYTE(clk_byte), .RST_BYTE(video_reset), .INIT_DONE(run_video),
    .PIX_VALID(pix_valid && !hold_pixels), .PIX_RGB565(pix_rgb565), .PIX_READY(video_pix_ready),
    .VID_WORD(vid_word), .VID_REQ(vid_req), .VID_LINE_RDY(vid_line_rdy), .VID_RD(vid_rd)
  );
  mipi_tx tx (
    .CLK_BYTE(clk_byte), .RST_BYTE(video_reset), .INIT_REQ(1'b0),
    .INIT_BYTE(8'b0), .INIT_LAST(1'b0), .READY(1'b1), .LOCK(1'b1),
    .VID_REQ(vid_req), .VID_LINE_RDY(vid_line_rdy), .VID_WORD(vid_word),
    .VID_RD(vid_rd), .BURST_START(burst_start)
  );
  ppu_psram_metrics metrics (
    .CLK_BYTE(clk_byte), .RST_BYTE(video_reset), .BURST_START(burst_start), .VID_RD(vid_rd),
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
    if (address == BASE + 17) contents = 32'hffffffff;
  endfunction

  integer pixel_index = 0, pixels_checked = 0, period_sys = 0, sys_max = 0, line_acks = 0;
  reg [31:0] expected_pair;
  always @(negedge clk_byte) if (run_video && pix_valid && pix_ready) begin
    expected_pair = contents(BASE + (pixel_index >> 1));
    if (pix_rgb565 !== ((pixel_index & 1) ? expected_pair[31:16] : expected_pair[15:0]))
      $fatal(1, "Píxel de framebuffer incorrecto: %0d", pixel_index);
    pixel_index = pixel_index == 129599 ? 0 : pixel_index + 1;
    pixels_checked = pixels_checked + 1;
  end
  always @(posedge sys_clk) begin
    if (!run_video || !reader_cyc) period_sys = 0;
    else begin
      period_sys = period_sys + 1;
      if (logical_ack) begin
        if (line_acks == 179) begin
          if (period_sys > sys_max) sys_max = period_sys;
          line_acks = 0;
        end else line_acks = line_acks + 1;
      end
    end
  end

  // Scoreboard independiente del tamaño en el segmento: la dirección del CA
  // debe señalar al primer beat lógico aún pendiente, incluso en la vuelta.
  reg check_segments = 0, accepted = 0, saw_last = 0, selected_before = 0;
  integer checked_acks = 0, checked_selections = 0, acks_at_select = 0;
  integer expected_count, low_cycles, low_max_ticks = 0, high_min_ticks = 65535;
  integer high_cycles;
  realtime selected_at, deselected_at;
  reg [29:0] selected_address;
  always @(negedge cs_n[0]) if (check_segments) begin
    if (selected_before) begin
      high_cycles = $rtoi(($realtime - deselected_at) / 12.5);
      if (high_cycles < 16) $fatal(1, "CS# alto: %0d ticks", high_cycles);
      if (high_cycles < high_min_ticks) high_min_ticks = high_cycles;
    end
    selected_before = 1;
    selected_at = $realtime;
    selected_address = (run_video ? BASE : test_base) + checked_acks % 64800;
    acks_at_select = checked_acks;
    expected_count = 180 - checked_acks % 180;
    if (expected_count > SEG_WORDS) expected_count = SEG_WORDS;
  end
  always @(posedge cs_n[0]) if (check_segments) begin
    deselected_at = $realtime;
    low_cycles = $rtoi(($realtime - selected_at) / 12.5);
    if (low_cycles >= 272 || cs_fault)
      $fatal(1, "CS# bajo: %0d ticks, ACK útiles en selección=%0d",
             low_cycles, checked_acks - acks_at_select);
    if (low_cycles > low_max_ticks) low_max_ticks = low_cycles;
    if (checked_acks - acks_at_select != expected_count)
      $fatal(1, "Selección con %0d ACK, esperados %0d",
             checked_acks - acks_at_select, expected_count);
    if (checked_acks % 180 == 0 &&
        checked_selections + 1 != (checked_acks / 180) * ((180 + SEG_WORDS - 1) / SEG_WORDS))
      $fatal(1, "Número de selecciones incorrecto al cerrar línea");
    if (byte_offset - (selected_address << 2) < 4 * expected_count ||
        byte_offset - (selected_address << 2) > 4 * expected_count + 24)
      $fatal(1, "Cola de bytes fuera de cota: %0d", byte_offset - (selected_address << 2));
    checked_selections = checked_selections + 1;
  end
  always @(posedge sys_clk) if (check_segments) begin
    if (segment_err) $fatal(1, "Fallo %0d en segmento", segment_fault);
    if (accept_read && core_idle) begin
      if (accepted || (checked_selections > 0 && !saw_last) || !idle || !high_ok_sys)
        $fatal(1, "Aceptación inicial sin fence o con aceptación pendiente");
      saw_last = 0;
    end
    if (rx_last) saw_last = 1;
    if (segment_ack) begin
      if (!(accepted || accept_read) || !raw_cyc ||
          logical_adr !== ((run_video ? BASE : test_base) + checked_acks % 64800) ||
          wb_dat_r !== contents(logical_adr))
        $fatal(1, "ACK/dato fuera de orden: beat %0d ADR=%h dato=%h",
               checked_acks, logical_adr, wb_dat_r);
      if (logical_cti !== (checked_acks % 180 == 179 ? 3'b111 : 3'b010))
        $fatal(1, "CTI del lector cambió");
      checked_acks = checked_acks + 1;
      accepted = 0;
    end else if (accept_read) begin
      if (accepted) $fatal(1, "Dos aceptaciones sin respuesta");
      accepted = 1;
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
        if (check_segments && (!ca[47] || byte_offset !== (selected_address << 2)))
          $fatal(1, "CA empieza en %h, esperado %h", byte_offset, selected_address << 2);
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
  reg guarded = 0, segmented = 0;
  task start_segment_line(input [29:0] address);
    begin
      launch(0);
      wb_adr = address;
      wb_cti = 3'b010;
    end
  endtask

  task step_reader(input integer next_beat);
    begin
      @(negedge sys_clk);
      wb_adr = wb_adr + 1'b1;
      if (next_beat == 179) wb_cti = 3'b111;
      if (next_beat == 180) begin
        wb_cyc = 0;
        wb_stb = 0;
      end
    end
  endtask

  task reset_segment;
    begin
      #1 reset_request = 1;
      #1;
      if (!cs_n[0] || reset_n[0] || segment_ack || segment_err)
        $fatal(1, "Corte durante selección/drenaje");
      finish_beat();
      repeat (20) begin
        @(posedge sys_clk);
        if (segment_ack || segment_err) $fatal(1, "Respuesta de época cancelada");
      end
      @(negedge sys_clk);
      reset_request = 0;
      wait (idle);
      repeat (5) begin
        @(posedge sys_clk);
        if (segment_ack || segment_err) $fatal(1, "Respuesta residual tras reset");
      end
    end
  endtask

  task test_segmented;
    begin
      @(negedge sys_clk);
      use_segment = 1;

      // Abortos con una aceptación pendiente y al llegar al fence de cierre.
      start_segment_line(BASE + 180);
      wait (!cs_n[0]);
      if (segment_ack) $fatal(1, "Se esperaba una lectura pendiente");
      reset_segment();
      start_segment_line(BASE);
      for (beat=0; beat<SEG_WORDS; beat=beat+1) begin
        do @(posedge sys_clk); while (!segment_ack);
        if (wb_dat_r !== contents(wb_adr)) $fatal(1, "Datos durante recuperación");
        step_reader(beat + 1);
      end
      if (raw_cyc || cs_n[0]) $fatal(1, "Se esperaba cierre con CS# bajo");
      reset_segment();

      // ERR domina incluso si la respuesta real ya está presente.
      start_segment_line(BASE + 180);
      wait (wb_ack);
      illegal = 1;
      @(posedge sys_clk);
      if (!wb_ack || !segment_err || segment_ack || segment_fault != 2)
        $fatal(1, "Prioridad o causa de ERR incorrecta");
      illegal = 0;
      reset_segment();

      if (SEG_WORDS > 1) begin
        start_segment_line(BASE);
        do @(posedge sys_clk); while (!segment_ack);
        step_reader(1);
        // Privar al core de la continuación sin bajar el CYC del lector.
        force raw_cyc = 0;
        force raw_stb = 0;
        wait (!core_read_active);
        @(posedge sys_clk);
        if (!segment_err || segment_fault != 1 || segment_ack || segment_cyc)
          $fatal(1, "Cierre prematuro no detectado");
        @(negedge sys_clk);
        release raw_cyc;
        release raw_stb;
        repeat (32) begin
          @(negedge sys_clk);
          if (raw_cyc || segment_ack) $fatal(1, "Reapertura tras cierre prematuro");
        end
        reset_segment();
      end

      if (SEG_WORDS == 20 && !$test$plusargs("video")) begin
        start_segment_line(BASE);
        for (beat=0; beat<SEG_WORDS; beat=beat+1) begin
          do @(posedge sys_clk); while (!segment_ack);
          step_reader(beat + 1);
        end
        illegal = 1;
        @(posedge sys_clk);
        if (!segment_err || segment_fault != 2 || segment_ack || segment_cyc)
          $fatal(1, "Error entre segmentos no aisló el bus");
        @(negedge sys_clk);
        illegal = 0;
        reset_segment();
      end

      // Cierre sano con last retenido artificialmente: idle no es evidencia
      // suficiente. Retener después HIGH_OK_SYS comprueba el otro permiso.
      test_base = SEG_WORDS == 1 ? BASE : BASE + 359*180;
      selected_before = 0;
      check_segments = 1;
      hold_rx = 1;
      start_segment_line(test_base);
      for (beat=0; beat<SEG_WORDS; beat=beat+1) begin
        do @(posedge sys_clk); while (!segment_ack);
        step_reader(beat + 1);
      end
      wait (idle && rx_deferred);
      repeat (4) begin
        @(negedge sys_clk);
        if (raw_cyc || segment_ack || wb_adr != test_base + SEG_WORDS ||
            !wb_cyc || !wb_stb || !cs_n[0])
          $fatal(1, "Reabrió sin marcador consumido");
      end
      hold_rx = 0;
      hold_high = 1;
      accept_delayed_last = 1;
      repeat (4) begin
        @(negedge sys_clk);
        if (raw_cyc || segment_ack || !cs_n[0])
          $fatal(1, "Reabrió sin permiso de separación");
      end
      accept_delayed_last = 0;
      hold_high = 0;
      for (; beat<(SEG_WORDS == 1 ? 2 : 180); beat=beat+1) begin
        do @(posedge sys_clk); while (!segment_ack);
        step_reader(beat + 1);
      end
      if (SEG_WORDS == 1) begin
        wait (idle);
        if (checked_selections != 2 || checked_acks != 2)
          $fatal(1, "DAT-READ-DRAIN con segmento unitario");
        $display("PASS segmentos unitarios: descarte y reanudación");
        check_segments = 0;
        reset_segment();
      end else begin
        wait (idle);
        @(negedge sys_clk);
        if (checked_selections != (180 + SEG_WORDS - 1) / SEG_WORDS || checked_acks != 180)
          $fatal(1, "Cierre de la última línea de la reserva");
        // Segunda línea sin esperas impuestas: tiempo de servicio del banco.
        checked_acks = 0;
        checked_selections = 0;
        saw_last = 0;
        test_base = BASE;
        start_segment_line(test_base);
        start_time = $time;
        for (beat=0; beat<180; beat=beat+1) begin
          do @(posedge sys_clk); while (!segment_ack);
          duration = $time - start_time;
          step_reader(beat + 1);
        end
        wait (idle);
        @(negedge sys_clk);
        if (SEG_WORDS == 20 ? (duration + 12) / 25 > 1429 : (duration + 12) / 25 <= 1429)
          $fatal(1, "Resultado inesperado para el plazo con segmento de %0d", SEG_WORDS);
        $display("MODELO N=%0d: %0d ACK, %0d selecciones, W=%0d sys, CS# bajo max=%0d alto min=%0d ticks",
                 SEG_WORDS, checked_acks, checked_selections, (duration + 12) / 25,
                 low_max_ticks, high_min_ticks);
      end

      if ($test$plusargs("video")) begin
        checked_acks = 0;
        checked_selections = 0;
        saw_last = 0;
        run_video = 1;
        wait (frames == 2);
        // FRAMES incrementa al medir 742→0, incluido el del segundo cuadro.
        #1;
        if (cs_fault || sys_max > 1429 || byte_max != 1166 || byte_wrap != 1166 ||
            byte_errors != 0 || payload_errors != 0 || checked_acks < 129600 ||
            checked_selections < 6480 || pixels_checked < 259200)
          $fatal(1, "Régimen segmentado: W=%0d max=%0d cruce=%0d err=%0d payload=%0d ACK=%0d CA=%0d",
                 sys_max, byte_max, byte_wrap, byte_errors, payload_errors,
                 checked_acks, checked_selections);
        $display("MODELO segmentado PSRAM→DSI: %0d cuadros, W_max=%0d, byte_max=%0d, 727→728=%0d, CS# bajo max=%0d alto min=%0d ticks",
                 frames, sys_max, byte_max, byte_wrap, low_max_ticks, high_min_ticks);
        if ($test$plusargs("late_wrap")) begin
          wait (checked_acks == 3*64800);
          // El lector puede precargar con más de una activa de antelación.
          // Retener la entrega de la línea 0 hasta después del arbitraje.
          wait (!reader_cyc);
          wait (reader_cyc && reader_adr == BASE);
          hold_pixels = 1;
          wait (metrics.NEXT_PERIOD == 728 && metrics.ELAPSED >= 1168);
          if (vid_req || burst_start) $fatal(1, "Admitió la corta sin línea 0");
          @(posedge clk_byte);
          hold_pixels = 0;
          wait (byte_errors != 0);
          if (byte_errors != 1 || byte_wrap <= 1166 || payload_errors != 0 || cs_fault)
            $fatal(1, "Primera pérdida de cadencia no ocurrió en 727→728");
          $display("PASS demora inyectada: primera pérdida en 727→728, intervalo=%0d", byte_wrap);
        end
      end
    end
  endtask

  initial begin
    guarded = $test$plusargs("guarded");
    segmented = $test$plusargs("segmented");
    if ($test$plusargs("waves")) begin
      $dumpfile(segmented ? "psram_segmented.vcd" : "psram_core.vcd");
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

    if (segmented) begin
      test_segmented;
      $finish;
    end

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
    if ($test$plusargs("video")) #55000000;
    else #2000000;
    $fatal(1, "Timeout de simulación: ACK=%0d cuadro=%0d periodo=%0d W=%0d",
           checked_acks, frames, metrics.NEXT_PERIOD, sys_max);
  end
endmodule
