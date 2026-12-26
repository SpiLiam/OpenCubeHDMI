// SPDX-FileCopyrightText: 2026 SpiLiam
// SPDX-License-Identifier: CERN-OHL-S-2.0
// Source: https://github.com/SpiLiam/OpenCubeHDMI
// Ten bits a clock on one pair of pins.
module pair (input wire clk, clk_x5, reset, input wire [9:0] word, output wire p, n);
    wire serial;
    OSER10 serializer (.Q(serial), .D0(word[0]), .D1(word[1]), .D2(word[2]), .D3(word[3]), .D4(word[4]), .D5(word[5]),
                       .D6(word[6]), .D7(word[7]), .D8(word[8]), .D9(word[9]), .PCLK(clk), .FCLK(clk_x5), .RESET(reset));
`ifdef OPEN_TOOLS
    // Enough to place, route and measure, not for a real board.
    TLVDS_OBUF buffer (.I(serial), .O(p), .OB(n));
`else
    assign p = serial;
    assign n = 1'b0;
`endif
endmodule
