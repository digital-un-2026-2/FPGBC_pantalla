module ppu_rgb_pack (
    input [15:0] P_CUR,
    input [1:0] RGB_PHASE,
    input WORD_VALID,
    output reg [15:0] VID_WORD
);
  wire [7:0] R = {P_CUR[15:11], P_CUR[15:13]};
  wire [7:0] G = {P_CUR[10:5], P_CUR[10:9]};
  wire [7:0] B = {P_CUR[4:0], P_CUR[4:2]};

  always @(*) begin
    VID_WORD = 16'h0000;
    if (WORD_VALID) begin
      case (RGB_PHASE)
        2'd0: VID_WORD = {G, R};
        2'd1: VID_WORD = {R, B};
        2'd2: VID_WORD = {B, G};
        default: VID_WORD = 16'h0000;
      endcase
    end
  end
endmodule
