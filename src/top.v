// SPDX-FileCopyrightText: 2026 SpiLiam
// SPDX-License-Identifier: CERN-OHL-S-2.0
// Source: https://github.com/SpiLiam/OpenCubeHDMI
// Sipeed Tang Primer 25K with its dock and the PMOD DVI module: 1080p60 test picture with sound.
// Button S1 held: no sound data (plain DVI), to see what a screen refuses.
module top (
    input  wire       clk_50m,
    input  wire       button,
    output wire       led,
`ifdef OPEN_TOOLS
    output wire [2:0] tmds_n,
    output wire       tmds_clk_n,
`endif
    output wire [2:0] tmds_p,
    output wire       tmds_clk_p
);
`ifndef OPEN_TOOLS
    // The official tool drives the opposite pin by itself: the pins are LVCMOS33D in primer25k.cst.
    wire [2:0] tmds_n;
    wire       tmds_clk_n;
`endif
    wire clk, clk_x5, locked;
    pll pll (clk_50m, clk, clk_x5, locked);

    reg [7:0] wait_lock = 0;
    reg       reset = 1;
    always @(posedge clk or negedge locked)
        if (!locked) begin wait_lock <= 0; reset <= 1; end
        else begin
            if (!(&wait_lock)) wait_lock <= wait_lock + 8'd1;
            reset <= !(&wait_lock);
        end

    reg [1:0] pressed = 0;
    always @(posedge clk) pressed <= {pressed[0], button};

    wire [11:0] x;
    wire [10:0] y;
    wire [23:0] rgb;
    wire        strobe;
    wire [15:0] left, right;
    wire [9:0]  word [0:2];
    pattern pattern (clk, reset, x, y, rgb, strobe, left, right);
    hdmi_tx tx (clk, reset, !pressed[1], x, y, rgb, strobe, left, right, word[0], word[1], word[2]);

    genvar i;
    generate
        for (i = 0; i < 3; i = i + 1) begin : lane
            pair pair (clk, clk_x5, reset, word[i], tmds_p[i], tmds_n[i]);
        end
    endgenerate
    pair pair_clk (clk, clk_x5, reset, 10'b0000011111, tmds_clk_p, tmds_clk_n);

    reg [26:0] blink = 0;
    always @(posedge clk) blink <= blink + 27'd1;
    assign led = blink[26];
endmodule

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
