// SPDX-FileCopyrightText: 2026 SpiLiam
// SPDX-License-Identifier: CERN-OHL-S-2.0
// Source: https://github.com/SpiLiam/OpenCubeHDMI
`timescale 1ns/1ps
// Tests uart_bridge.v connected to menu.v: '?' status dump, live setting commands, Flash save pulse, and factory reset.
module bench_uart;
    localparam BAUD_DIV = 16;
    localparam SECOND   = 2000;
    reg clk54 = 1'b0;
    always #9.259 clk54 = !clk54;

    reg reset = 1'b1;
    reg rx = 1'b1;
    wire tx;
    wire cmd_stb;
    wire [7:0] cmd_id;
    wire [3:0] cmd_val;

    wire [1:0] res, edge_mode, scan_mode, hdmi_mode, aud_route, offered;
    wire [2:0] mask_mode, color_prof, zoom_mode, test_pat, aud_gain, preset;
    wire [3:0] line, seconds;
    wire       wide, deint_ela, tv_range, bt709, i2s_delay, auto_prof, page, toast, flash_saved;
    wire       open, asking, pad_seen, cfg_tog;
    wire       flash_save_req;
    wire [79:0] flash_save_data;
    reg        saw_save = 1'b0;

    menu #(.SECOND(SECOND)) m (
        clk54, reset,
        2'd1, 2'd0, 1'b0, 2'd0, 3'd0, 1'b1, 1'b0, 1'b0, 3'd0, 3'd0, 2'd0, 3'd0, 2'd0, 3'd0, 1'b0,
        1'b1, 2'b00,
        3'b010, 1'b1,
        1'b0, 80'd0, 1'b0,
        cmd_stb, cmd_id, cmd_val,
        res, wide, edge_mode, scan_mode, mask_mode, deint_ela, tv_range, bt709,
        color_prof, zoom_mode, hdmi_mode, test_pat, aud_route, aud_gain, i2s_delay, auto_prof, preset,
        open, asking, page, toast, flash_saved, line, offered, seconds, pad_seen,
        flash_save_req, flash_save_data, cfg_tog
    );

    uart_bridge #(.BAUD_DIV(BAUD_DIV)) dut (
        clk54, reset, rx, tx,
        res, wide, edge_mode, scan_mode, mask_mode, deint_ela, tv_range, bt709,
        color_prof, zoom_mode, hdmi_mode, test_pat, aud_route, aud_gain, i2s_delay, auto_prof, preset,
        3'b010, 1'b1, 1'b1, 1'b1, 1'b0, 3'd5, 3'd4, 1'b0,
        cmd_stb, cmd_id, cmd_val
    );

    always @(posedge clk54) if (flash_save_req) saw_save <= 1'b1;

    task send_byte(input [7:0] b);
        integer i;
        begin
            rx = 1'b0; repeat (BAUD_DIV) @(posedge clk54);
            for (i = 0; i < 8; i = i + 1) begin
                rx = b[i]; repeat (BAUD_DIV) @(posedge clk54);
            end
            rx = 1'b1; repeat (BAUD_DIV * 2) @(posedge clk54);
        end
    endtask

    reg [7:0] rx_buf [0:127];
    integer   rx_len = 0;
    task recv_line;
        integer i, guard;
        reg [7:0] ch;
        begin
            rx_len = 0;
            guard  = 0;
            while (guard < 40000) begin
                // wait for start bit
                if (tx === 1'b0) begin
                    repeat (BAUD_DIV + BAUD_DIV / 2) @(posedge clk54);
                    for (i = 0; i < 8; i = i + 1) begin
                        ch[i] = tx;
                        repeat (BAUD_DIV) @(posedge clk54);
                    end
                    rx_buf[rx_len] = ch;
                    rx_len = rx_len + 1;
                    if (ch == 8'h0A) guard = 40000;
                end else begin
                    @(posedge clk54);
                    guard = guard + 1;
                end
            end
        end
    endtask

    integer fail = 0;
    task check(input cond, input [511:0] msg);
        begin
            if (!cond) begin $display("BAD  %0s", msg); fail = fail + 1; end
            else $display("ok   %0s", msg);
        end
    endtask

    task send_cmd_expect(input [7:0] c0, input [7:0] c1, input [7:0] exp0);
        begin
            fork
                begin
                    send_byte(c0);
                    if (c1 != 8'd0) send_byte(c1);
                end
                recv_line;
            join
            check(rx_len >= 4 && rx_buf[0] == exp0, "uart command ACK");
        end
    endtask

    initial begin
        repeat (10) @(posedge clk54);
        reset = 1'b0;
        repeat (10) @(posedge clk54);

        // 1. Status dump '?'
        fork send_byte("?"); recv_line; join
        check(rx_len == 69 && rx_buf[0] == "O" && rx_buf[1] == "K" && rx_buf[4] == "1"
              && rx_buf[55] == "1" && rx_buf[56] == "1" && rx_buf[61] == "5" && rx_buf[62] == "4"
              && rx_buf[65] == "Q" && rx_buf[66] == "0",
              "uart '?' returns 69-byte status with res=1, L=1110, VU=540, Q0");

        // 1b. One-click PRESET via UART ('q3' = CRT PVM)
        send_cmd_expect("q", "3", "O");
        repeat (20) @(posedge clk54);
        check(preset == 3'd3 && edge_mode == 2'd2 && scan_mode == 2'd2 && mask_mode == 3'd1 && color_prof == 3'd1,
              "uart 'q3' applies CRT PVM preset");
        fork send_byte("?"); recv_line; join
        check(rx_len == 69 && rx_buf[65] == "Q" && rx_buf[66] == "3",
              "uart '?' reflects Q3 preset");

        // 2. Live setting setters (manual tweak resets preset to 0 CUSTOM)
        send_cmd_expect("r", "2", "O");
        send_cmd_expect("m", "5", "O");
        send_cmd_expect("c", "7", "O");
        send_cmd_expect("z", "3", "O");
        send_cmd_expect("g", "3", "O");
        send_cmd_expect("a", "2", "O");
        send_cmd_expect("b", "1", "O");
        send_cmd_expect("i", "1", "O");
        repeat (20) @(posedge clk54);
        check(res == 2'd2 && mask_mode == 3'd5 && color_prof == 3'd7 && zoom_mode == 3'd3
              && aud_gain == 3'd3 && aud_route == 2'd2 && bt709 == 1'b1 && i2s_delay == 1'b1 && preset == 3'd0,
              "uart setters update all menu outputs and reset preset to CUSTOM");

        // 3. Save to flash 's'
        send_cmd_expect("s", 8'd0, "S");
        repeat (10) @(posedge clk54);
        check(saw_save && !flash_saved, "uart 's' asks for the save, and does not say yet that it is done");

        // 4. Factory reset 'X'
        send_cmd_expect("X", 8'd0, "R");
        repeat (20) @(posedge clk54);
        check(res == 2'd1 && mask_mode == 3'd0 && color_prof == 3'd0 && zoom_mode == 3'd0
              && aud_gain == 3'd0 && aud_route == 2'd0 && bt709 == 1'b0 && i2s_delay == 1'b0,
              "uart 'X' restores factory defaults");

        if (fail != 0) begin $display("FAIL %0d uart checks", fail); $finish; end
        $display("ALL UART CHECKS PASSED");
        $finish;
    end
endmodule
