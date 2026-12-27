// SPDX-FileCopyrightText: 2026 SpiLiam
// SPDX-License-Identifier: CERN-OHL-S-2.0
// Source: https://github.com/SpiLiam/OpenCubeHDMI
// The whole chip: console on one side, screen on the other, plus optional USB-C UART & SPI NOR Flash persistence.
module top_cube (
    input  wire       clk54,
    input  wire [7:0] data,
    input  wire       csel, bit_clock, side, bit_in,
    input  wire       pad_wire,
    input  wire [1:0] board,
    input  wire       silent,
    input  wire       uart_rx,
    output wire       uart_tx,
    output wire       flash_cs_n,
    output wire       flash_sclk,
    output wire       flash_mosi,
    input  wire       flash_miso,
    output wire       led,
    output wire [2:0] tmds_p,
    output wire       tmds_clk_p
);
    wire clk, clk_x5, locked, fast_clk;
    pll_cube pll (clk54, fast_clk, clk, clk_x5, locked);

    // Power-on reset for the menu (in clk54, which never stops during clock switches).
    reg [7:0] wait54 = 8'd0;
    reg       menu_reset = 1'b1;
    always @(posedge clk54) begin
        if (!(&wait54)) wait54 <= wait54 + 8'd1;
        menu_reset <= !(&wait54);
    end

    // Async-assert, sync-deassert reset bridge on PLL lock before gating wait_lock.
    reg [1:0] lock_rst = 2'b11;
    always @(posedge clk or negedge locked)
        if (!locked) lock_rst <= 2'b11;
        else         lock_rst <= {lock_rst[0], 1'b0};

    reg [7:0] wait_lock = 8'd0;
    reg       reset = 1'b1;
    reg       oser_reset /* synthesis syn_preserve = 1 */ = 1'b1;
    always @(posedge clk)
        if (lock_rst[1]) begin wait_lock <= 8'd0; reset <= 1'b1; oser_reset <= 1'b1; end
        else begin
            if (!(&wait_lock)) wait_lock <= wait_lock + 8'd1;
            reset      <= !(&wait_lock);
            oser_reset <= !(&wait_lock);
        end

    reg [1:0] silent_in;
    always @(posedge clk) silent_in <= {silent_in[0], silent};

    wire [9:0] word [0:3];
    cube cube (
        clk54, data, csel, bit_clock, side, bit_in, 1'b0,
        pad_wire, board,
        2'd1, 2'd0, 1'b0, 2'd0, 3'd0, 1'b1, 1'b0, 1'b0, 3'd0, 3'd0, 2'd0, 3'd0, 2'd0, 3'd0,
        uart_rx, uart_tx,
        flash_cs_n, flash_sclk, flash_mosi, flash_miso,
        menu_reset,
        clk, reset, !silent_in[1],
        fast_clk, word[0], word[1], word[2], word[3], led
    );
    wire [2:0] tmds_n;
    wire       tmds_clk_n;
    genvar i;
    generate
        for (i = 0; i < 3; i = i + 1) begin : lane
            pair pair (clk, clk_x5, oser_reset, word[i], tmds_p[i], tmds_n[i]);
        end
    endgenerate
    pair pair_clk (clk, clk_x5, oser_reset, word[3], tmds_clk_p, tmds_clk_n);
endmodule
