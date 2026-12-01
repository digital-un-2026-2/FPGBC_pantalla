`timescale 1ns / 1ps

module rgb_word_packer_TB;
  reg [23:0] RGB;
  reg [1:0] RGB_PHASE;
  wire [15:0] VID_WORD;

  reg [47:0] bytes_par;
  integer par;

  rgb_word_packer dut (
      .RGB(RGB), .RGB_PHASE(RGB_PHASE), .VID_WORD(VID_WORD)
  );

  task automatic comprobar_palabra(input [1:0] fase, input [15:0] esperada);
    begin
      RGB_PHASE = fase;
      #1;
      if (VID_WORD !== esperada)
        $fatal(1, "RGB=%h fase=%0d: VID_WORD=%h, esperada=%h",
               RGB, fase, VID_WORD, esperada);
    end
  endtask

  initial begin
    if ($test$plusargs("waves")) begin
      $dumpfile("rgb_word_packer_TB.fst");
      $dumpvars(0, rgb_word_packer_TB);
    end

    RGB = 24'h123456;
    comprobar_palabra(2'd3, 16'h0000);

    RGB = 24'h000000;
    comprobar_palabra(2'd0, 16'h0000);
    comprobar_palabra(2'd1, 16'h0000);
    comprobar_palabra(2'd2, 16'h0000);

    RGB = 24'h123456;
    for (par = 0; par < 3; par = par + 1) begin
      comprobar_palabra(2'd0, 16'h3412);
      bytes_par[47:32] = {VID_WORD[7:0], VID_WORD[15:8]};
      comprobar_palabra(2'd1, 16'h1256);
      bytes_par[31:16] = {VID_WORD[7:0], VID_WORD[15:8]};
      comprobar_palabra(2'd2, 16'h5634);
      bytes_par[15:0] = {VID_WORD[7:0], VID_WORD[15:8]};
      if (bytes_par !== 48'h123456123456)
        $fatal(1, "Par %0d: bytes D0, D1 = %h, esperados 123456123456", par, bytes_par);
    end

    // Tras la novena palabra cambian el color y la fase a la vez.
    RGB = 24'h9ab2cd;
    comprobar_palabra(2'd0, 16'hb29a);

    $display("PASS: rgb_word_packer");
    $finish;
  end
endmodule
