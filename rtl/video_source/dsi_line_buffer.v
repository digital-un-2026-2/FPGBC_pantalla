// Búfer de dos líneas entre un flujo de vídeo LiteX y MIPI_TX.
// Entrada en ↑CLK_BYTE: campos de video_data_layout con valid/ready. Sólo los
// píxeles con DE ocupan el búfer; VSYNC descarta la línea parcial y marca
// la siguiente como línea 0 del cuadro de origen.
// Salida en ↓CLK_BYTE: contrato VID_* de MIPI_TX (1080 palabras por línea).
// SCALE replica cada píxel y cada línea de origen; SRC_WIDTH*SCALE = 720.
// El enlace marca el ritmo: S_READY baja con los dos bancos llenos.
// Las ráfagas cortas no llevan píxeles: tras la última línea activa se
// ofrecen sin esperar datos, y la línea 0 sólo se exige para la primera
// activa. Desde el reset, el primer VSS sí espera la línea 0 (como antes).
module dsi_line_buffer #(
    parameter integer SRC_WIDTH = 360,
    parameter integer SCALE = 2,
    parameter integer V_FRONT_PORCH = 15  // El mismo valor que MIPI_TX.
) (
    input CLK_BYTE,
    input RST_BYTE,  // Síncrono activo en 1: cubrir un ↑ y el ↓ siguiente.
    input INIT_DONE,

    input S_VALID,
    output S_READY,
    input S_DE,
    input S_VSYNC,
    input [7:0] S_R, S_G, S_B,

    input VID_RD,
    input BURST_START,  // De MIPI_TX: ráfaga admitida, leída en ↓.
    output VID_REQ,
    output VID_LINE_RDY,
    output reg [15:0] VID_WORD
);
  localparam integer OUT_LINES = 720;
  localparam integer SRC_LINES = OUT_LINES / SCALE;
  localparam integer W_IDX = $clog2(SRC_WIDTH);
  localparam integer W_TAG = $clog2(SRC_LINES);
  localparam [W_IDX-1:0] LAST_IDX = SRC_WIDTH - 1;
  localparam [W_TAG-1:0] LAST_TAG = SRC_LINES - 1;
  localparam [8:0] LAST_GROUP = 9'd359;  // 360 pares de píxeles de salida.
  localparam [9:0] LAST_LINE = OUT_LINES - 1;
  // VFP + VSS + 7 cortas (VSA+VBP) entre la última activa y la primera.
  localparam [9:0] BLANK_BURSTS = V_FRONT_PORCH + 8;

  // Tokens por banco: el escritor los alterna en ↑ y el lector en ↓. Cada
  // lado usa una copia registrada en su flanco para que S_READY y la
  // prelectura sólo dependan de registros propios.
  reg [1:0] FILL_TGL, FREE_SEEN;  // ↑
  reg [1:0] FREE_TGL, FILL_SEEN;  // ↓
  wire [1:0] FULL_WR = FILL_TGL ^ FREE_SEEN;
  wire [1:0] FULL_RD = FILL_SEEN ^ FREE_TGL;

  // Escritura (↑) -------------------------------------------------------------
  reg WR_BANK;
  reg [W_IDX-1:0] WR_IDX;
  reg [W_TAG-1:0] NEXT_TAG, TAG0, TAG1;
  wire WR_FREE = !FULL_WR[WR_BANK];
  wire WRITE = !RST_BYTE && S_VALID && S_DE && !S_VSYNC && WR_FREE;
  wire WR_LAST = WRITE && WR_IDX == LAST_IDX;

  // Blanking y VSYNC se consumen siempre; sólo un píxel espera banco libre.
  // Así la fuente cruza su blanking vertical mientras el enlace emite las
  // dos últimas líneas y la línea 0 llega a tiempo para la primera corta.
  assign S_READY = !RST_BYTE && (!S_DE || S_VSYNC || WR_FREE);

  always @(posedge CLK_BYTE) begin
    if (RST_BYTE) begin
      FILL_TGL <= 2'b00;
      FREE_SEEN <= 2'b00;
      WR_BANK <= 1'b0;
      WR_IDX <= 0;
      NEXT_TAG <= 0;
    end else begin
      FREE_SEEN <= FREE_TGL;
      if (S_VSYNC) begin
        WR_IDX <= 0;
        NEXT_TAG <= 0;
      end else if (WRITE) begin
        WR_IDX <= WR_LAST ? 0 : WR_IDX + 1'b1;
        if (WR_LAST) begin
          FILL_TGL[WR_BANK] <= !FILL_TGL[WR_BANK];
          WR_BANK <= !WR_BANK;
          NEXT_TAG <= NEXT_TAG == LAST_TAG ? 0 : NEXT_TAG + 1'b1;
        end
      end
    end
  end

  // La etiqueta se publica con el token; el lector no la usa antes.
  always @(posedge CLK_BYTE) begin
    if (WR_LAST && !WR_BANK) TAG0 <= NEXT_TAG;
    if (WR_LAST && WR_BANK) TAG1 <= NEXT_TAG;
  end

  // Lectura (↓) ---------------------------------------------------------------
  reg RD_BANK, HEAD_VALID;
  reg [8:0] GROUP;
  reg [1:0] PHASE;
  reg [9:0] OUT_LINE;
  reg [9:0] BLANK_LEFT;  // Ráfagas cortas pendientes antes de la próxima activa.
  reg [23:0] P_A, P_B, RAM_Q;
  wire [W_TAG-1:0] HEAD_TAG = RD_BANK ? TAG1 : TAG0;
  wire [W_TAG-1:0] EXPECT = OUT_LINE / SCALE;
  wire HEAD_FULL = !RST_BYTE && FULL_RD[RD_BANK] && !HEAD_VALID;
  // Una línea atrasada respecto al cuadro DSI se descarta; una adelantada
  // se repite hasta que el cuadro la alcance. Así se realinea tras VSYNC.
  wire STALE = HEAD_FULL && HEAD_TAG < EXPECT;
  wire PREFETCH = HEAD_FULL && HEAD_TAG >= EXPECT;

  wire WORD_VALID = !RST_BYTE && INIT_DONE && HEAD_VALID;
  wire ADV = WORD_VALID && VID_RD;
  wire FINISH_GROUP = ADV && PHASE == 2'd2;
  wire FINISH_LINE = FINISH_GROUP && GROUP == LAST_GROUP;
  wire [9:0] NEXT_LINE = OUT_LINE == LAST_LINE ? 10'd0 : OUT_LINE + 10'd1;
  wire [W_TAG-1:0] NEXT_EXPECT = NEXT_LINE / SCALE;
  wire RELEASE = FINISH_LINE && (NEXT_LINE == 0 || NEXT_EXPECT > HEAD_TAG);

  // P_A es el píxel par de salida y P_B el impar. Con SCALE=2 son el mismo
  // píxel de origen; con SCALE=1, P_B se lee mientras sale la palabra 0.
  wire RESTART = PREFETCH || (FINISH_LINE && !RELEASE);
  wire LOAD_A = RESTART || (FINISH_GROUP && !FINISH_LINE);
  wire LOAD_B = SCALE == 1 ? ADV && PHASE == 2'd0 : LOAD_A;
  wire RAM_RD_EN = LOAD_A || LOAD_B;
  wire [10:0] PAIR = {GROUP, 1'b0};
  wire [10:0] NEXT_SRC = RESTART ? 11'd0 :
                         SCALE == 2 ? {2'b00, GROUP} + 11'd1 :
                         PHASE == 2'd0 ? PAIR + 11'd1 : PAIR + 11'd2;
  wire [W_IDX-1:0] RD_IDX = NEXT_SRC[W_IDX-1:0];

  // La BSRAM usa ↑; la prelectura y P_A/P_B conservan el contrato en ↓.
  // Escritura y lectura nunca coinciden en banco (tokens de arriba).
  (* ram_style = "block", no_rw_check *)
  reg [23:0] PIXELS [0:(2 << W_IDX) - 1];

  always @(posedge CLK_BYTE) begin
    if (WRITE) PIXELS[{WR_BANK, WR_IDX}] <= {S_R, S_G, S_B};
    if (RAM_RD_EN) RAM_Q <= PIXELS[{RD_BANK, RD_IDX}];
  end

  always @(negedge CLK_BYTE) begin
    if (RST_BYTE) begin
      FILL_SEEN <= 2'b00;
      FREE_TGL <= 2'b00;
      RD_BANK <= 1'b0;
      HEAD_VALID <= 1'b0;
      GROUP <= 9'd0;
      PHASE <= 2'd0;
      OUT_LINE <= 10'd0;
      BLANK_LEFT <= 10'd0;
    end else begin
      FILL_SEEN <= FILL_TGL;
      if (STALE || RELEASE) begin
        FREE_TGL[RD_BANK] <= !FREE_TGL[RD_BANK];
        RD_BANK <= !RD_BANK;
      end
      if (PREFETCH) HEAD_VALID <= 1'b1;
      if (RELEASE) HEAD_VALID <= 1'b0;
      if (ADV) PHASE <= PHASE == 2'd2 ? 2'd0 : PHASE + 2'd1;
      if (FINISH_GROUP) GROUP <= FINISH_LINE ? 9'd0 : GROUP + 9'd1;
      if (FINISH_LINE) OUT_LINE <= NEXT_LINE;
      // La última activa termina antes de admitir la siguiente ráfaga.
      if (FINISH_LINE && NEXT_LINE == 0) BLANK_LEFT <= BLANK_BURSTS;
      else if (BURST_START && BLANK_LEFT != 0) BLANK_LEFT <= BLANK_LEFT - 10'd1;
    end
    if (LOAD_A) P_A <= RAM_Q;
    if (LOAD_B) P_B <= RAM_Q;
  end

  wire IN_BLANK = !RST_BYTE && INIT_DONE && BLANK_LEFT != 0;
  assign VID_REQ = IN_BLANK || (WORD_VALID && GROUP == 0 && PHASE == 2'd0);
  assign VID_LINE_RDY = VID_REQ;

  // Píxel almacenado {R,G,B}. D0 = [7:0], D1 = [15:8]; R,G,B por píxel.
  wire [23:0] PB = SCALE == 2 ? P_A : P_B;
  always @(*) begin
    VID_WORD = 16'h0000;
    if (WORD_VALID) begin
      case (PHASE)
        2'd0: VID_WORD = {P_A[15:8], P_A[23:16]};  // G_A, R_A
        2'd1: VID_WORD = {PB[23:16], P_A[7:0]};    // R_B, B_A
        2'd2: VID_WORD = {PB[7:0], PB[15:8]};      // B_B, G_B
        default: VID_WORD = 16'h0000;
      endcase
    end
  end

`ifndef SYNTHESIS
  initial begin
    if (SCALE != 1 && SCALE != 2)
      $fatal(1, "DSI_LINE_BUFFER: SCALE debe ser 1 o 2");
    if (SRC_WIDTH * SCALE != 720)
      $fatal(1, "DSI_LINE_BUFFER: SRC_WIDTH*SCALE debe cubrir 720 píxeles");
  end
`endif
endmodule
