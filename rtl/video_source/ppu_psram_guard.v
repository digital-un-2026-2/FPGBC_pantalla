// Reset de extremo a extremo; los relojes no están conmutados por este bloque.
module ppu_psram_guard #(
    parameter integer CS_LOW_LIMIT = 272
) (
    input CLK_SYS, CLK_SYS2X,
    input RESET_REQ,
    input CS_N_RAW, PHY_IDLE,
    output MEM_CUT, RESET_N,
    output RST_MEM_SYS, RST_MEM_SYS2X,
    output reg MEM_READY,
    output reg CS_FAULT,
    output reg [15:0] CS_MAX_LOW, CS_MIN_HIGH
);
  wire CUT = RESET_REQ || CS_FAULT;
  // CS_FAULT domina los pads sin esperar al otro dominio; conserva la
  // medición hasta el reset externo. El margen incluye la ruta al IOB.
  assign MEM_CUT = CUT || !MEM_READY;
  reg [15:0] LOW_COUNT, HIGH_COUNT;
  reg PREV_CS_N, SEEN_SELECT;
  wire CS_N = CS_N_RAW || MEM_CUT;
  always @(posedge CLK_SYS2X or posedge RESET_REQ) begin
    if (RESET_REQ) begin
      LOW_COUNT <= 0;
      HIGH_COUNT <= 0;
      PREV_CS_N <= 1;
      SEEN_SELECT <= 0;
      CS_FAULT <= 0;
      CS_MAX_LOW <= 0;
      CS_MIN_HIGH <= 16'hffff;
    end else if (!CS_FAULT) begin
      PREV_CS_N <= CS_N;
      if (CS_N) begin
        LOW_COUNT <= 0;
        if (HIGH_COUNT != 16'hffff) HIGH_COUNT <= HIGH_COUNT + 1'b1;
      end else begin
        HIGH_COUNT <= 0;
        LOW_COUNT <= LOW_COUNT + 1'b1;
        if (LOW_COUNT >= CS_MAX_LOW) CS_MAX_LOW <= LOW_COUNT + 1'b1;
        if (LOW_COUNT == CS_LOW_LIMIT - 1) CS_FAULT <= 1;
        if (PREV_CS_N) begin
          if (SEEN_SELECT && HIGH_COUNT < CS_MIN_HIGH) CS_MIN_HIGH <= HIGH_COUNT;
          SEEN_SELECT <= 1;
        end
      end
    end
  end

  (* async_reg = "true" *) reg [7:0] SYS_RELEASE = 8'hff, PHY_RELEASE = 8'hff;
  (* async_reg = "true" *) reg [1:0] PHY_OK;
  assign RST_MEM_SYS = SYS_RELEASE[7];
  assign RST_MEM_SYS2X = PHY_RELEASE[7];
  always @(posedge CLK_SYS2X or posedge CUT)
    if (CUT) PHY_RELEASE <= 8'hff;
    else PHY_RELEASE <= {PHY_RELEASE[6:0], 1'b0};
  always @(posedge CLK_SYS or posedge CUT) begin
    if (CUT) begin
      SYS_RELEASE <= 8'hff;
      PHY_OK <= 0;
    end else begin
      SYS_RELEASE <= {SYS_RELEASE[6:0], 1'b0};
      PHY_OK <= {PHY_OK[0], !RST_MEM_SYS2X && PHY_IDLE && CS_N_RAW};
    end
  end

  // No soltar RESET# hasta que frontend y PHY tengan reloj y estén en reposo.
  reg [13:0] INIT_COUNT;
  always @(posedge CLK_SYS or posedge CUT) begin
    if (CUT) begin
      INIT_COUNT <= 0;
      MEM_READY <= 0;
    end else if (!RST_MEM_SYS && !MEM_READY &&
                 (INIT_COUNT >= 14'd40 || PHY_OK[1])) begin
      if (INIT_COUNT == 14'd8039)
        MEM_READY <= 1;
      else
        INIT_COUNT <= INIT_COUNT + 1'b1;
    end
  end
  assign RESET_N = !CUT && INIT_COUNT >= 14'd40;
endmodule
