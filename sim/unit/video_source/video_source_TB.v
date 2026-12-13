`timescale 1ns / 1ps

module video_source_TB #(
    parameter integer PROFILE = 0
);
  localparam integer T_CLK = 20;
  localparam integer PALABRAS = 1080;
  localparam integer LINEAS_CUADRO = 720;
  localparam [0:15*8-1] HUD_TEXT_1 = "PUNTOS:0042    ";
  localparam [0:15*8-1] HUD_TEXT_2 = "PUNTOS:0043    ";
  localparam [42:0] SPR0_RESET = {8'sd12, 8'sd10, 24'hff40a0, 3'b001};
  localparam [42:0] SPR1_RESET = {8'sd65, 8'sd10, 24'hff0000, 3'b011};
  localparam [42:0] SPR2_RESET = {8'sd89, 8'sd10, 24'hff8800, 3'b101};
  localparam [42:0] SPR0_BLACK = {8'sd25, 8'sd13, 24'h000000, 3'b001};
  localparam [42:0] SPR1_NEW = {8'sd22, 8'sd13, 24'h32f169, 3'b011};
  localparam [42:0] SPR2_NEW = {8'sd32, 8'sd13, 24'h9056ff, 3'b101};
  localparam [42:0] SPR0_CORNER = {-8'sd6, -8'sd1, 24'hde1234, 3'b001};
  localparam [42:0] SPR0_OFF = {SPR0_CORNER[42:1], 1'b0};
  localparam integer PRIMER_CRUCE = 2 * LINEAS_CUADRO + (13 + 6) * 6;
  localparam [0:56] OPACIDADES_CRUCE =
      57'b010_110_100_100_110_010_010_110_100_100_110_010_011_111_101_101_101_001_000;
  localparam integer W_CRC = 2 + PALABRAS;
  // Perfiles del banco de LINK_FSM. W0 llega tras LPX/PREP/ZERO y SoT.
  // El reloj del banco y estos límites no son ajustes físicos.
  localparam integer W0_OFFSET = (PROFILE == 0) ? 4 : 16;
  localparam integer C_LINE = (PROFILE == 0) ? 1091 : 1166;

  reg CLK_BYTE = 0;
  always #(T_CLK/2) CLK_BYTE = !CLK_BYTE;

  reg RST_BYTE = 1, FIN_ROM = 0, INIT_DONE;
  reg READY = 1, LOCK = 1, INIT_REQ = 0;
  reg RD_ESPURIO = 0;
  reg CMD_VALID = 0, SET_SPRITE = 0, WRITE_HUD = 0, COMMIT = 0;
  wire CMD_READY, COMMIT_APPLIED;
  reg [3:0] HUD_ROW = 0;
  reg [3:0] HUD_COL = 0;
  reg [7:0] HUD_CHAR = 0;
  reg [1:0] SPR_ID = 0;
  reg signed [7:0] SPR_X = 0, SPR_Y = 0;
  reg [23:0] SPR_COLOR = 0;
  reg [1:0] SPR_PATTERN = 0;
  reg SPR_ENABLE = 0;
  wire VID_REQ, VID_LINE_RDY;
  wire [15:0] VID_WORD;
  wire [6:0] PIX_X, PIX_Y;

  integer ciclo = 0, siguiente_admision, inicia_w0, ultima_admision, admisiones;
  reg PK_START;
  integer pack_word;
  reg RD_PAUSE = 0;
  wire RD_PACKER = (pack_word >= 2) && (pack_word < W_CRC) && !RD_PAUSE;
  wire VID_RD = RD_PACKER || RD_ESPURIO;

  integer lecturas, lineas, primera_admision;
  integer palabras_aceptadas;
  integer commits_aceptados = 0, commits_aplicados = 0;
  time ultima_lectura;

  video_source dut (
      .CLK_BYTE(CLK_BYTE), .RST_BYTE(RST_BYTE), .INIT_DONE(INIT_DONE), .VID_RD(VID_RD),
      .CMD_VALID(CMD_VALID), .CMD_READY(CMD_READY), .COMMIT_APPLIED(COMMIT_APPLIED),
      .SET_SPRITE(SET_SPRITE), .WRITE_HUD(WRITE_HUD), .COMMIT(COMMIT),
      .HUD_ROW(HUD_ROW), .HUD_COL(HUD_COL), .HUD_CHAR(HUD_CHAR),
      .SPR_ID(SPR_ID), .SPR_X(SPR_X), .SPR_Y(SPR_Y),
      .SPR_COLOR(SPR_COLOR), .SPR_PATTERN(SPR_PATTERN), .SPR_ENABLE(SPR_ENABLE),
      .WRITE_PAT(1'b0), .WRITE_BG(1'b0), .WRITE_FONT(1'b0),
      .MEM_ADDR(10'd0), .MEM_DATA(24'd0),
      .VID_REQ(VID_REQ), .VID_LINE_RDY(VID_LINE_RDY), .VID_WORD(VID_WORD),
      .PIX_X(PIX_X), .PIX_Y(PIX_Y)
  );

  // Acceso directo a ADV para insertar pausas dentro del payload y
  // comprobar la prioridad de reset que video_timing normalmente enmascara.
  reg RST_COUNT = 1, ADV_COUNT = 0;
  wire [6:0] COUNT_X, COUNT_Y;
  wire [1:0] COUNT_PHASE;
  wire COUNT_START, COUNT_END;
  integer palabras_contador = 0;
  reg contador_probado = 0;

  v_count contador (
      .CLK_BYTE(CLK_BYTE), .RST_BYTE(RST_COUNT), .ADV(ADV_COUNT),
      .RGB_PHASE(COUNT_PHASE), .AT_START(COUNT_START), .LINE_END(COUNT_END),
      .PIX_X(COUNT_X), .PIX_Y(COUNT_Y)
  );

  initial begin
    if ($test$plusargs("waves")) begin
      $dumpfile("video_source_TB.fst");
      $dumpvars(1, video_source_TB, dut);
    end
  end

  // INIT_SEQUENCER: END se publica en ↑ y habilita hasta reset.
  always @(posedge CLK_BYTE) begin
    if (RST_BYTE) INIT_DONE <= 0;
    else if (FIN_ROM) INIT_DONE <= 1;
  end

  // LINK_FSM: arbitra en ↑, agenda PK_START y no admite otra línea
  // antes del próximo turno. No modela el camino LP ni el PHY.
  always @(posedge CLK_BYTE) begin
    ciclo <= ciclo + 1;
    if (RST_BYTE) begin
      siguiente_admision <= 0;
      inicia_w0 <= -1;
      ultima_admision <= -1;
      admisiones <= 0;
      PK_START <= 0;
    end else begin
      PK_START <= (ciclo == inicia_w0);
      if (ciclo >= siguiente_admision && READY && LOCK && !INIT_REQ &&
          VID_REQ && VID_LINE_RDY) begin
        ultima_admision <= ciclo;
        admisiones <= admisiones + 1;
        inicia_w0 <= ciclo + W0_OFFSET;
        siguiente_admision <= ciclo + C_LINE;
      end
    end
  end

  // HS_PACKER: ↓0 inicia W0; al consumir W1 se activa VID_RD para
  // el ↓ siguiente. En CRC y después no hay lectura de la fuente.
  always @(negedge CLK_BYTE) begin
    if (RST_BYTE) pack_word <= 0;
    else if (pack_word == W_CRC + 1) pack_word <= 0;
    else if (!RD_PAUSE && (PK_START || pack_word != 0)) pack_word <= pack_word + 1;
  end

  `include "video_image.vh"

  function automatic [0:15*8-1] texto_cuadro(input integer fila);
    case (fila / LINEAS_CUADRO)
      0, 1: return HUD_RESET_TEXT;
      2, 3: return HUD_TEXT_1;
      default: return HUD_TEXT_2;
    endcase
  endfunction

  task automatic comprobar_texto(input integer fila);
    reg [0:15*8-1] visible;
    for (integer col = 0; col < 15; col = col + 1)
      visible[col*8 +: 8] = dut.hud.VISIBLE[col];
    if (visible !== texto_cuadro(fila))
      $fatal(1, "Fila %0d: HUD visible '%s', esperado '%s'", fila, visible, texto_cuadro(fila));
  endtask

  function automatic [42:0] sprite0_cuadro(input integer fila);
    case (fila / LINEAS_CUADRO)
      0, 1: return SPR0_RESET;
      2, 3: return SPR0_BLACK;
      default: return SPR0_CORNER;
    endcase
  endfunction

  function automatic [42:0] sprite1_cuadro(input integer fila);
    return fila < 2 * LINEAS_CUADRO ? SPR1_RESET : SPR1_NEW;
  endfunction

  function automatic [42:0] sprite2_cuadro(input integer fila);
    return fila < 2 * LINEAS_CUADRO ? SPR2_RESET : SPR2_NEW;
  endfunction

  task automatic comprobar_sprites(input integer fila);
    if ({dut.SPR0_X, dut.SPR0_Y, dut.SPR0_COLOR, dut.SPR0_PATTERN, dut.SPR0_ENABLE} !==
        sprite0_cuadro(fila) ||
        {dut.SPR1_X, dut.SPR1_Y, dut.SPR1_COLOR, dut.SPR1_PATTERN, dut.SPR1_ENABLE} !==
        sprite1_cuadro(fila) ||
        {dut.SPR2_X, dut.SPR2_Y, dut.SPR2_COLOR, dut.SPR2_PATTERN, dut.SPR2_ENABLE} !==
        sprite2_cuadro(fila))
      $fatal(1, "Fila %0d: atributos visibles de sprites incorrectos", fila);
  endtask

  task automatic escribir_sprite(input [1:0] id, input [42:0] entrada);
    CMD_VALID = 1;
    SET_SPRITE = 1;
    SPR_ID = id;
    {SPR_X, SPR_Y, SPR_COLOR, SPR_PATTERN, SPR_ENABLE} = entrada;
    @(negedge CLK_BYTE);
    if (CMD_READY !== 1'b1) $fatal(1, "SET_SPRITE no se aceptó");
    #2;
    CMD_VALID = 0;
    SET_SPRITE = 0;
    comprobar_sprites(lineas);
  endtask

  task automatic escribir_hud(input [3:0] col, input [7:0] code);
    CMD_VALID = 1;
    WRITE_HUD = 1;
    HUD_COL = col;
    HUD_CHAR = code;
    @(negedge CLK_BYTE);
    if (CMD_READY !== 1'b1) $fatal(1, "WRITE_HUD no se aceptó");
    #2;
    CMD_VALID = 0;
    WRITE_HUD = 0;
    comprobar_texto(lineas);
  endtask

  task automatic solicitar_commit(input bit coincide);
    CMD_VALID = 1;
    COMMIT = 1;
    @(negedge CLK_BYTE);
    if (CMD_READY !== 1'b1 || dut.FRAME_ADVANCE !== coincide)
      $fatal(1, "COMMIT no se aceptó en el flanco previsto (coincide=%b)", coincide);
    #2;
    CMD_VALID = 0;
    COMMIT = 0;
    if ({CMD_READY, COMMIT_APPLIED} !== 2'b00)
      $fatal(1, "COMMIT debe quedar pendiente sin aplicarse en el flanco de aceptación");
  endtask

  task automatic comprobar_raster(input string momento, input integer n,
                                  input [6:0] x, y, input [1:0] fase,
                                  input inicio, fin);
    integer indice;
    reg [6:0] x_esperado, y_esperado;
    reg [1:0] fase_esperada;
    begin
      indice = n % PALABRAS;
      x_esperado = indice / 9;
      y_esperado = (n / (PALABRAS * 6)) % 120;
      fase_esperada = indice % 3;
      if (x !== x_esperado || y !== y_esperado)
        $fatal(1, "%s n=%0d: (X,Y)=(%0d,%0d), esperado (%0d,%0d)",
               momento, n, x, y, x_esperado, y_esperado);
      if ({fase, inicio, fin} !== {fase_esperada, (indice == 0), (indice == PALABRAS-1)})
        $fatal(1, "%s n=%0d: RGB_PHASE=%0d AT_START=%b LINE_END=%b incoherentes",
               momento, n, fase, inicio, fin);
    end
  endtask

  task automatic comprobar_contador(input string momento);
    comprobar_raster(momento, palabras_contador, COUNT_X, COUNT_Y, COUNT_PHASE,
                     COUNT_START, COUNT_END);
  endtask

  task automatic paso_contador(input bit reset, avance);
    begin
      RST_COUNT = reset;
      ADV_COUNT = avance;
      @(posedge CLK_BYTE); #1;
      comprobar_contador("v_count después de ↑");
      @(negedge CLK_BYTE);
      comprobar_contador("v_count antes de ↓");
      if (reset) palabras_contador = 0;
      else if (avance) palabras_contador = palabras_contador + 1;
      #1;
      comprobar_contador("v_count después de ↓");
    end
  endtask

  initial begin
    @(negedge CLK_BYTE); #1;
    comprobar_contador("v_count reset inicial");
    repeat (8) paso_contador(0, 1);
    repeat (3) paso_contador(0, 0);  // X=0 hasta consumir la novena palabra.
    paso_contador(0, 1);
    repeat (6 * PALABRAS - 10) paso_contador(0, 1);
    repeat (3) paso_contador(0, 0);  // LINE_END de la sexta línea: (119,0).
    paso_contador(0, 1);            // Solo al consumirla publica (0,1).
    repeat (17) paso_contador(0, 1);
    paso_contador(1, 1);            // X, Y y fase no nulas antes del reset.
    paso_contador(0, 0);
    paso_contador(0, 1);
    contador_probado = 1;
    $display("PASS: raster con pausas en cambio de X y LINE_END, sexta línea y reset con ADV=1");
  end

  task automatic comprobar_fuente(input string momento, input integer fila, indice, input bit oferta);
    reg [15:0] esperado;
    reg [1:0] fase;
    begin
      esperado = scene_word(fila, indice, sprite0_cuadro(fila), sprite1_cuadro(fila),
                             sprite2_cuadro(fila), texto_cuadro(fila));
      fase = indice % 3;
      if ({VID_REQ, VID_LINE_RDY} !== {oferta, oferta})
        $fatal(1, "ciclo %0d %s: VID_REQ/VID_LINE_RDY=%b/%b, esperado %b/%b",
               ciclo, momento, VID_REQ, VID_LINE_RDY, oferta, oferta);
      // Los píxeles repetidos no deben ocultar un salto de índice.
      if (dut.count.ADDR !== indice[10:0] || dut.RGB_PHASE !== fase)
        $fatal(1, "ciclo %0d %s: ADDR/fase=%0d/%0d, esperado %0d/%0d",
               ciclo, momento, dut.count.ADDR, dut.RGB_PHASE, indice, fase);
      if (VID_WORD !== esperado)
        $fatal(1, "ciclo %0d %s: fila %0d P%0d = %04h, esperado %04h",
               ciclo, momento, fila, indice, VID_WORD, esperado);
    end
  endtask

  task automatic comprobar_posicion(input string momento);
    integer indice, fila;
    begin
      indice = (lecturas == PALABRAS) ? 0 : lecturas;
      fila = (lecturas == PALABRAS) ? lineas + 1 : lineas;
      comprobar_fuente(momento, fila, indice, INIT_DONE && (indice == 0));
      comprobar_raster(momento, palabras_aceptadas, PIX_X, PIX_Y, dut.RGB_PHASE,
                        dut.AT_START, dut.count.LINE_END);
    end
  endtask

  always @(posedge CLK_BYTE) begin
    #1;
    if (!RST_BYTE) comprobar_posicion("después de ↑");
  end

  // Se toma el valor anterior a ↓ igual que el packer y se comprueba aparte
  // el que publica la fuente después de que actualicen los registros.
  always @(negedge CLK_BYTE) begin
    reg aplica;
    aplica = !RST_BYTE && RD_PACKER && lecturas == PALABRAS - 1 &&
             (lineas == 2 * LINEAS_CUADRO - 1 || lineas == 4 * LINEAS_CUADRO - 1);
    if (dut.SCENE_APPLY !== aplica && !RST_BYTE)
      $fatal(1, "Pulso común incorrecto en fila %0d P%0d", lineas, lecturas);
    if (!RST_BYTE && CMD_VALID && CMD_READY && COMMIT)
      commits_aceptados = commits_aceptados + 1;
    if (RST_BYTE) begin
      palabras_aceptadas = 0;
      lecturas = 0;
      lineas = 0;
      ultima_lectura = 0;
      #1;
      comprobar_posicion("reset después de ↓");
      comprobar_texto(0);
      comprobar_sprites(0);
      if ({CMD_READY, COMMIT_APPLIED, dut.SCENE_APPLY} !== 3'b000)
        $fatal(1, "Reset no deshabilitó la interfaz de escena");
       if ({dut.sprites.PENDING0, dut.sprites.PENDING1, dut.sprites.PENDING2} !==
           {SPR0_RESET, SPR1_RESET, SPR2_RESET})
         $fatal(1, "Reset no restauró los atributos pendientes de los tres sprites");
    end else begin
      comprobar_posicion("antes de ↓");
      if (INIT_DONE && VID_RD) palabras_aceptadas = palabras_aceptadas + 1;
      if (RD_PACKER) begin
        if (!INIT_DONE || VID_RD !== 1'b1 || lecturas != pack_word - 2 ||
             lecturas >= PALABRAS || (ultima_lectura != 0 && $time - ultima_lectura != T_CLK))
          $fatal(1, "ciclo %0d: lectura inesperada/separada en W%0d (%0d previas)",
                  ciclo, pack_word, lecturas);
        if (lecturas == PALABRAS - 1 && (lineas + 1) % LINEAS_CUADRO == 0) begin
          comprobar_texto(lineas);
          comprobar_sprites(lineas);
        end
        // El comparador de VID_WORD cubre las tres fases en cada frontera.
         if (lineas == PRIMER_CRUCE && lecturas >= 24*9 && lecturas < 43*9 &&
             {dut.SPR0_OPAQUE, dut.SPR1_OPAQUE, dut.SPR2_OPAQUE} !==
             OPACIDADES_CRUCE[3*(lecturas/9 - 24) +: 3])
           $fatal(1, "Cruce: opacidades incorrectas en P%0d", lecturas);
         if (lineas == PRIMER_CRUCE && lecturas >= 37*9 && lecturas < 38*9) begin
           if (VID_WORD !== 16'h0000)
             $fatal(1, "El negro opaco debe ganar sobre los otros sprites en P%0d", lecturas);
        end
        // Con el sprite recortado, el HUD deja pasar (0,0) y tapa (1,1).
        if ((lineas == 4 * LINEAS_CUADRO && lecturas == 0) ||
            (lineas == 4 * LINEAS_CUADRO + 6 && lecturas == 9)) begin
          if ({dut.HUD_OPAQUE, dut.SPR0_OPAQUE} !== {(lecturas != 0), 1'b1})
            $fatal(1, "HUD sobre sprite: faltó el solapamiento o el hueco");
        end
        lecturas = lecturas + 1;
        ultima_lectura = $time;
      end else if (pack_word == W_CRC) begin
        if (VID_RD !== 1'b0 || lecturas != PALABRAS)
          $fatal(1, "ciclo %0d: llegó el CRC con %0d lecturas y VID_RD=%b", ciclo, lecturas, VID_RD);
        lineas = lineas + 1;
        lecturas = 0;
        ultima_lectura = 0;
      end else if (RD_PAUSE) begin
        // Pausa inyectada: al reanudar debe consumirse la misma palabra.
        ultima_lectura = 0;
      end
      #1;
      comprobar_posicion("después de ↓");
      if (lecturas == PALABRAS && (lineas + 1) % LINEAS_CUADRO == 0) begin
        comprobar_texto(lineas + 1);  // Ya en (0,0), antes de consumir P0.
        comprobar_sprites(lineas + 1);
      end
    end
    if (COMMIT_APPLIED !== aplica)
      $fatal(1, "COMMIT_APPLIED incorrecto en fila %0d P%0d", lineas, lecturas);
    if (COMMIT_APPLIED) commits_aplicados = commits_aplicados + 1;
  end

  task automatic esperar_bloqueado(input integer n, esperadas, input string causa);
    repeat (n) begin
      @(negedge CLK_BYTE); #2;
      if (admisiones !== esperadas || RD_PACKER !== 1'b0)
        $fatal(1, "ciclo %0d %s: admisiones=%0d, se esperaban %0d sin lecturas",
               ciclo, causa, admisiones, esperadas);
    end
  endtask

  task automatic pausar_payload(input integer fila, indice);
    reg [23:0] color;
    begin
      wait (lineas == fila && lecturas == indice);
      #2;
      color = dut.RGB;
      RD_PAUSE = 1;
      repeat (3) begin
        @(negedge CLK_BYTE); #2;
        if (VID_RD !== 1'b0 || lineas != fila || lecturas != indice || dut.RGB !== color)
          $fatal(1, "El color o la posición cambió en la pausa: fila %0d P%0d", fila, indice);
        if (indice == PALABRAS - 1 && (fila + 1) % LINEAS_CUADRO == 0) begin
          comprobar_texto(fila);
          comprobar_sprites(fila);
        end
      end
      RD_PAUSE = 0;
    end
  endtask

  task automatic publicar_end;
    begin
      FIN_ROM = 1;
      @(posedge CLK_BYTE); #2;
      FIN_ROM = 0;
      if (INIT_DONE !== 1'b1 || admisiones !== 0)
        $fatal(1, "ciclo %0d: END se perdió o se admitió en el ↑ que lo publica", ciclo);
      comprobar_fuente("↑ publica INIT_DONE", 0, 0, 1);
    end
  endtask

  task automatic admitir_en_proximo_flanco(input integer n);
    begin
      @(posedge CLK_BYTE); #2;
      if (admisiones !== n || ultima_admision !== ciclo - 1)
        $fatal(1, "ciclo %0d: se perdió o se adelantó la admisión %0d", ciclo - 1, n);
    end
  endtask

  // Invocado después de ↓; mantiene reset en el ↑ y ↓ siguientes.
  task automatic reiniciar(input integer indice_previo);
    begin
      RST_BYTE = 1;
      #1;
      comprobar_fuente("reset antes del ↑", lineas, indice_previo, 0);
      @(posedge CLK_BYTE); #1;
      comprobar_fuente("reset después del ↑", lineas, indice_previo, 0);
      comprobar_sprites(lineas);  // El reset aún no ha alcanzado un ↓.
      @(negedge CLK_BYTE); #2;
      comprobar_fuente("reset después del ↓", 0, 0, 0);
      if (INIT_DONE !== 1'b0 || admisiones !== 0 || lineas !== 0 || RD_PACKER !== 1'b0)
        $fatal(1, "El reset común no abortó la transacción modelada");
      RST_BYTE = 0;
    end
  endtask

  initial begin
    repeat (2) @(negedge CLK_BYTE);
    #2;
    RST_BYTE = 0;
    esperar_bloqueado(4, 0, "antes de INIT_DONE con enlace listo");
    RD_ESPURIO = 1;
    esperar_bloqueado(4, 0, "VID_RD fuera de inicialización no avanza");
    RD_ESPURIO = 0;

    READY = 0;
    publicar_end;
    esperar_bloqueado(C_LINE + 7, 0, "READY=0: la oferta no vence");
    LOCK = 0;
    READY = 1;
    esperar_bloqueado(6, 0, "LOCK=0");
    LOCK = 1;
    INIT_REQ = 1;  // Contención sintética para verificar prioridad de LP.
    esperar_bloqueado(9, 0, "INIT_REQ prioritario");
    INIT_REQ = 0;
    $display("PASS p%0d: bloqueo por INIT_DONE y oferta retenida con READY/LOCK/prioridad LP", PROFILE);

    admitir_en_proximo_flanco(1);
    primera_admision = ultima_admision;
    repeat (C_LINE - 1) @(posedge CLK_BYTE);
    #2;
    if (admisiones !== 1 || lineas !== 1)
      $fatal(1, "Duplicación de admisión o primera línea incompleta");
    admitir_en_proximo_flanco(2);
    if (ultima_admision - primera_admision != C_LINE)
      $fatal(1, "Las dos admisiones no están separadas por C_LINE");
    wait (lineas == 2);
    #2;
    READY = 0;
    esperar_bloqueado(C_LINE + 2, 2, "oferta siguiente sin una tercera admisión");
    $display("PASS p%0d: dos líneas sin duplicados, 1080 palabras RGB888 cada una, C_LINE=%0d",
             PROFILE, C_LINE);

    reiniciar(0);  // Aborta una solicitud todavía pendiente.
    READY = 1;
    esperar_bloqueado(5, 0, "reset de oferta requiere nuevo END");
    publicar_end;
    admitir_en_proximo_flanco(1);
    wait (lecturas == 53);
    #2;
    reiniciar(53);  // Aborta con VID_RD alto y un color distinto del inicial.
    esperar_bloqueado(5, 0, "no se reanuda la línea parcial");
    publicar_end;
    admitir_en_proximo_flanco(1);
    if (!$test$plusargs("waves")) begin
      wait (lineas == 0 && lecturas == 20);
      #2;
      escribir_hud(9, "4");
      escribir_hud(10, "2");
      escribir_sprite(0, SPR0_BLACK);
      escribir_sprite(1, SPR1_NEW);
      escribir_sprite(2, SPR2_NEW);
      escribir_sprite(3, SPR0_OFF);  // ID reservado; no altera ninguna entrada.
    end
    pausar_payload(0, 44);  // Última fase de la columna 0 de ROM.
    wait (lineas == 1);
    #2;
    $display("PASS p%0d: reset en espera y en carga; vuelve a P0 tras INIT_DONE", PROFILE);
    if (!$test$plusargs("waves")) begin
      pausar_payload(29, PALABRAS - 1);  // Última palabra de la fila 0 de ROM.
      pausar_payload(LINEAS_CUADRO - 1, PALABRAS - 1);
      wait (lineas == LINEAS_CUADRO && lecturas == 20);
      #2;
      comprobar_sprites(lineas);
      comprobar_texto(lineas);
      solicitar_commit(0);

      // Presenta una escritura durante la espera, incluso en el flanco
      // de aplicación. Se retira sin transferir antes del siguiente ↓.
      CMD_VALID = 1;
      WRITE_HUD = 1;
      HUD_COL = 9;
      HUD_CHAR = "9";
      pausar_payload(2 * LINEAS_CUADRO - 1, PALABRAS - 1);
      @(negedge CLK_BYTE);
      if ({CMD_READY, dut.FRAME_ADVANCE} !== 2'b01)
        $fatal(1, "Una escritura en espera no debe entrar en el flanco de publicación");
      #2;
      CMD_VALID = 0;
      WRITE_HUD = 0;
      if ({CMD_READY, COMMIT_APPLIED} !== 2'b11 || commits_aplicados != 1)
        $fatal(1, "La primera publicación debe devolver READY y un acuse");

      wait (lineas == 2 * LINEAS_CUADRO && lecturas == 20);
      #2;
      escribir_sprite(0, SPR0_CORNER);
      escribir_hud(10, "3");
      pausar_payload(3 * LINEAS_CUADRO - 1, PALABRAS - 1);
      solicitar_commit(1);

      wait (lineas == 4 * LINEAS_CUADRO + 6 && lecturas == 10);
      #2;
      $display("PASS p%0d: pausas antes del cambio de columna y de fila de ROM", PROFILE);
      $display("PASS p%0d: VID_WORD en el cruce con tres sprites y negro opaco", PROFILE);
      escribir_sprite(0, SPR0_OFF);
      solicitar_commit(0);
      reiniciar(12);
      #1;
      if (CMD_READY !== 1'b1 || commits_aceptados != 3 || commits_aplicados != 2)
        $fatal(1, "Esperados tres COMMIT aceptados, dos aplicados y uno cancelado por reset");
      $display("PASS p%0d: cuadro sin COMMIT, publicación atómica desde P0, coincidencia diferida y 1080 palabras/línea", PROFILE);
      $display("PASS p%0d: escritura bloqueada, acuse único y reset cancela el COMMIT pendiente", PROFILE);
    end
    wait (contador_probado);
    $finish;
  end

  initial begin
    #((4 * LINEAS_CUADRO + 150) * C_LINE * T_CLK);
    $fatal(1, "Tiempo agotado en video_source_TB");
  end
endmodule
