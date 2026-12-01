// Ráfaga lógica de 180 palabras; una aceptación inicial por selección física.
module ppu_psram_segmenter #(
    parameter integer SEG_WORDS = 20
) (
    input CLK_SYS, RST_SYS, ENABLE,
    input WB_CYC, WB_STB, WB_LEGAL,
    output WB_ACK, WB_ERR,
    output RAW_CYC, RAW_LAST,
    input RAW_ACK, ACCEPT_READ, CORE_IDLE, CORE_READ_ACTIVE,
    input MEM_IDLE, HIGH_OK_SYS, RX_LAST,
    output [1:0] FAULT
);
    localparam [2:0] ESPERA = 0, ABRE = 1, LEE = 2, CIERRA = 3, FALLO = 4;
    localparam [7:0] SEG_LIMIT = SEG_WORDS;

    reg [2:0] state;
    reg [7:0] line_beat;
    reg [4:0] seg_left;
    reg rx_fin;
    reg [10:0] elapsed;
    wire request = WB_CYC && WB_STB;
    wire permitted = ENABLE && !RST_SYS;
    wire last_line = line_beat == 8'd179;
    wire last_segment = seg_left == 1;
    wire final_close = state == CIERRA && line_beat == 8'd180;
    wire fence = MEM_IDLE && HIGH_OK_SYS;
    wire closing = state == CIERRA && rx_fin && fence;
    wire [7:0] remaining = 8'd180 - line_beat;
    wire [4:0] length = remaining < SEG_LIMIT ? remaining[4:0] : SEG_LIMIT[4:0];

    wire legal_error = request && !WB_LEGAL;
    wire early_end = state == LEE && !CORE_READ_ACTIVE;
    wire lost_request = !request &&
                        (state == ABRE || state == LEE || (state == CIERRA && !final_close));
    // elapsed=0 en el primer ↑ que observa CYC, un ciclo después del lanzamiento.
    wire timeout = final_close ? elapsed == 11'd63 && !closing
                               : request && elapsed == 11'd2047;
    assign FAULT = !permitted || state == FALLO ? 2'd0 :
                   legal_error ? 2'd2 :
                   (early_end || lost_request || timeout) ? 2'd1 : 2'd0;
    assign RAW_CYC = permitted && request && WB_LEGAL && FAULT == 0 &&
                     ((state == ABRE && CORE_IDLE) || (state == LEE && CORE_READ_ACTIVE));
    assign RAW_LAST = last_segment;
    assign WB_ACK = RAW_CYC && state == LEE && RAW_ACK;
    assign WB_ERR = permitted && request && FAULT != 0;

    always @(posedge CLK_SYS) begin
        if (!permitted) begin
            state <= ESPERA;
            line_beat <= 0;
            seg_left <= 0;
            rx_fin <= 0;
            elapsed <= 0;
        end else if (FAULT != 0) begin
            state <= FALLO;
        end else begin
            if ((WB_ACK && last_line && last_segment) || (!request && !final_close))
                elapsed <= 0;
            else
                elapsed <= elapsed + 1'b1;

            case (state)
                ESPERA: if (request && fence) begin
                    seg_left <= length;
                    rx_fin <= 0;
                    state <= ABRE;
                end
                ABRE: if (ACCEPT_READ)
                    state <= LEE;
                LEE: if (WB_ACK) begin
                    seg_left <= seg_left - 1'b1;
                    line_beat <= line_beat + 1'b1;
                    if (last_segment)
                        state <= CIERRA;
                end
                CIERRA: begin
                    if (RX_LAST)
                        rx_fin <= 1;
                    if (closing) begin
                        if (final_close) begin
                            line_beat <= 0;
                            state <= ESPERA;
                        end else begin
                            seg_left <= length;
                            rx_fin <= 0;
                            state <= ABRE;
                        end
                    end
                end
                FALLO: state <= FALLO;
                default: state <= FALLO;
            endcase
        end
    end
endmodule
