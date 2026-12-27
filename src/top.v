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

    wire [11:0] x, x_ext;
    wire [10:0] y, y_ext;
    wire [23:0] rgb;
    wire        strobe;
    wire [15:0] left, right;
    wire [9:0]  word [0:3];
    pattern pattern (clk, reset, x, y, rgb, strobe, left, right);
    wire        half, v_neg;
    wire [11:0] h_active, h_total, h_sync, h_sync_end;
    wire [10:0] v_active, v_total, v_sync, v_sync_end;
    wire [4:0]  lines;
    wire [1:0]  stretch;
    wire [7:0]  shape, code;
    formats formats (clk, 2'd1, 3'b000, 1'b0, 1'b0, half, v_neg, h_active, h_total, h_sync, h_sync_end, v_active, v_total, v_sync, v_sync_end,
                     lines, stretch, shape, code);
    wire        even, odd;
    hdmi_tx tx (clk, reset, half, h_active, h_total, h_sync, h_sync_end, v_active, v_total, v_sync, v_sync_end,
                5'd0, stretch, shape, code, 1'b0, !pressed[1], 1'b0, 1'b0, 1'b0, 1'b0, 1'b0, v_neg, x, y, x_ext, y_ext, even, odd, rgb, 20'd148750, strobe, left, right, word[0], word[1], word[2], word[3]);

    genvar i;
    generate
        for (i = 0; i < 3; i = i + 1) begin : lane
            pair pair (clk, clk_x5, reset, word[i], tmds_p[i], tmds_n[i]);
        end
    endgenerate
    pair pair_clk (clk, clk_x5, reset, word[3], tmds_clk_p, tmds_clk_n);

    reg [26:0] blink = 0;
    always @(posedge clk) blink <= blink + 27'd1;
    assign led = blink[26];
endmodule
