// Diagnóstico pasivo. Cada intervalo comienza en el mismo flanco que
// FRAME_TIMING consume BURST_START; el primer intervalo no tiene predecesor.
module ppu_psram_metrics (
    input CLK_BYTE, RST_BYTE, BURST_START, VID_RD,
    output reg [15:0] BYTE_MAX, BYTE_WRAP, BYTE_ERRORS, PAYLOAD_ERRORS,
    output reg [31:0] FRAMES
);
  reg SEEN_BURST;
  reg [9:0] NEXT_PERIOD, CURRENT_PERIOD;
  reg [15:0] ELAPSED;
  reg [10:0] WORDS;
  reg READING, READ_ENDED, GAP;
  wire ACTIVE = CURRENT_PERIOD >= 8 && CURRENT_PERIOD < 728;

  always @(negedge CLK_BYTE) begin
    if (RST_BYTE) begin
      SEEN_BURST <= 0;
      NEXT_PERIOD <= 0;
      CURRENT_PERIOD <= 0;
      ELAPSED <= 0;
      WORDS <= 0;
      READING <= 0;
      READ_ENDED <= 0;
      GAP <= 0;
      BYTE_MAX <= 0;
      BYTE_WRAP <= 0;
      BYTE_ERRORS <= 0;
      PAYLOAD_ERRORS <= 0;
      FRAMES <= 0;
    end else if (BURST_START) begin
      if (SEEN_BURST) begin
        if (ELAPSED > BYTE_MAX) BYTE_MAX <= ELAPSED;
        if (ELAPSED != 1166 && BYTE_ERRORS != 16'hffff)
          BYTE_ERRORS <= BYTE_ERRORS + 1'b1;
        if (NEXT_PERIOD == 728) BYTE_WRAP <= ELAPSED;
        if ((GAP || WORDS != (ACTIVE ? 11'd1080 : 11'd0)) && PAYLOAD_ERRORS != 16'hffff)
          PAYLOAD_ERRORS <= PAYLOAD_ERRORS + 1'b1;
        if (NEXT_PERIOD == 0) FRAMES <= FRAMES + 1'b1;
      end
      NEXT_PERIOD <= NEXT_PERIOD == 742 ? 0 : NEXT_PERIOD + 1'b1;
      CURRENT_PERIOD <= NEXT_PERIOD;
      SEEN_BURST <= 1;
      ELAPSED <= 1;
      WORDS <= 0;
      READING <= 0;
      READ_ENDED <= 0;
      GAP <= 0;
    end else begin
      if (ELAPSED != 16'hffff) ELAPSED <= ELAPSED + 1'b1;
      if (VID_RD) begin
        if (WORDS != 11'h7ff) WORDS <= WORDS + 1'b1;
        READING <= 1;
        if (READ_ENDED) GAP <= 1;
      end else if (READING) READ_ENDED <= 1;
    end
  end
endmodule
