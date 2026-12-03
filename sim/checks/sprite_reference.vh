  function automatic bit sprite_pixel(input integer x, y, input [42:0] entry);
    reg [0:63] mask;
    integer dx, dy;
    dx = x - int'($signed(entry[42:35]));
    dy = y - int'($signed(entry[34:27]));
    if (!entry[0] || dx < 0 || dx >= 16 || dy < 0 || dy >= 16)
      return 0;
    case (entry[2:1])
      0: mask = 64'h183c7edbff245aa5;
      1: mask = 64'h003c7edbff240000;
      2: mask = 64'h000010387cfefe00;
      default: return 0;
    endcase
    return mask[8 * (dy / 2) + dx / 2];
  endfunction
