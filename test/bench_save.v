// SPDX-FileCopyrightText: 2026 SpiLiam
// SPDX-License-Identifier: CERN-OHL-S-2.0
// Source: https://github.com/SpiLiam/OpenCubeHDMI
`timescale 1ns/1ps
// The settings through the whole way: menu, flash_cfg, a model of the memory, and the next start.
module bench_save;
    localparam SECOND = 20000;
    reg clk54 = 0, reset = 1;
    always #9.259 clk54 = !clk54;

    reg  [1:0]  board = 0;
    reg  [2:0]  mode = 3'b010;          // {pal, fast, interlaced}: 480p
    reg         shown = 0, stb = 0, dead = 0;
    reg  [7:0]  id = 0;
    reg  [3:0]  val = 0;
    wire        boot_done, load_valid, busy, save_done, save_req, cs_n, sclk, mosi, open, asking, page, saved, aprof;
    wire [79:0] load_data, save_data;
    wire [1:0]  res, edge_mode;
    wire [2:0]  preset, zoom;
    wire [3:0]  line;
    reg         miso = 1;
    flash_cfg flash (clk54, reset, save_req, save_data, boot_done, load_valid, load_data, busy, save_done, cs_n, sclk, mosi, dead || miso);
    menu #(.SECOND(SECOND)) menu (
        clk54, reset, 2'd1, 2'd0, 1'b0, 2'd0, 3'd0, 1'b1, 1'b0, 1'b0, 3'd0, 3'd0, 2'd0, 3'd0, 2'd0, 3'd0, 1'b0,
        1'b1, board, mode, shown,
`ifdef FIRST_RECORD
        load_valid, load_data, save_done,
`else
        load_valid && boot_done, load_data, save_done,
`endif
        stb, id, val,
        res, , edge_mode, , , , , , , zoom, , , , , , aprof, preset, open, asking, page, , saved, line, , , , save_req, save_data,
    );

    // 8 KB of memory: read, write enable, erase, program, status
    reg [7:0]  mem [0:8191];
    reg [7:0]  cmd, in, out;
    reg [23:0] addr;
    integer    bits, i, fail = 0, busy_reads = 0;
    reg        wren = 0;
    initial for (i = 0; i < 8192; i = i + 1) mem[i] = 8'hFF;
    always @(negedge cs_n) begin bits = 0; cmd = 0; end
    always @(posedge sclk) if (!cs_n) begin
        in = {in[6:0], mosi}; bits = bits + 1;
        if (bits == 8) cmd = in;
        if (bits == 32) addr = {addr[15:0], in};
        else if (bits == 16 || bits == 24) addr = {addr[15:0], in};
        if (bits > 32 && bits % 8 == 0 && cmd == 8'h02 && wren) begin mem[addr[12:0]] = mem[addr[12:0]] & in; addr = addr + 1; end
    end
    always @(negedge sclk) if (!cs_n) begin
        if (cmd == 8'h03 && bits >= 32) begin out = mem[addr[12:0] + (bits - 32) / 8]; miso <= out[7 - bits % 8]; end
        if (cmd == 8'h05 && bits >= 8)  miso <= bits % 8 == 7 ? busy_reads > 0 : 1'b0;
    end
    always @(posedge cs_n) begin
        if (cmd == 8'h05 && busy_reads > 0) busy_reads = busy_reads - 1;
        if (cmd == 8'h20 && wren) begin for (i = 0; i < 4096; i = i + 1) mem[{addr[12], 12'd0} + i] = 8'hFF; busy_reads = 20; end
        if (cmd == 8'h02) busy_reads = 20;
        if (cmd == 8'h06) wren = 1; else if (cmd == 8'h02 || cmd == 8'h20) wren = 0;
        miso <= 1;
    end

    task check(input cond, input [639:0] msg);
        begin $display("%0s   %0s", cond ? "ok" : "BAD", msg); if (!cond) fail = fail + 1; end
    endtask
    task say(input [7:0] i, input [3:0] v);
        begin @(negedge clk54); id = i; val = v; stb = 1; @(negedge clk54); stb = 0; repeat (5) @(negedge clk54); end
    endtask
    task save; begin say("s", 0); wait (busy); wait (!busy); repeat (5) @(negedge clk54); end endtask
    task start(input [2:0] m, input [1:0] b);
        begin
            shown = 0; mode = m; board = b; reset = 1; repeat (20) @(negedge clk54); reset = 0;
            wait (boot_done); repeat (20) @(negedge clk54); board = 0;
            shown = 1; repeat (20) @(negedge clk54);
            wait (!busy); repeat (20) @(negedge clk54);
        end
    endtask
    task press(input [1:0] b);
        begin board = b; repeat (SECOND / 100) @(negedge clk54); board = 0; repeat (SECOND / 100) @(negedge clk54); end
    endtask

    initial begin
        start(3'b010, 0);
        say("e", 1); save; say("e", 2); save;
        start(3'b010, 0);
        check(edge_mode == 2, "the next start takes the last settings saved, not the first");

        say("e", 1); say("s", 0);
        check(!saved, "SAVED is not shown before it is written");
        wait (save_done); repeat (5) @(negedge clk54);
        check(saved, "SAVED is shown once written");

        // a profile for each mode: 480p ULTRA, 480i SMOOTH
        say("f", 1); say("q", 7);
        mode = 3'b001; repeat (20) @(negedge clk54);
        say("e", 1); save;
        start(3'b010, 0);
        check(edge_mode == 3, "automatic profiles: 480p finds its own after a start");
        mode = 3'b001; repeat (20) @(negedge clk54);
        check(edge_mode == 1, "automatic profiles: and 480i too");
        start(3'b001, 0);
        mode = 3'b010; repeat (20) @(negedge clk54);
        check(edge_mode == 3 && preset == 0, "automatic profiles: 480i first, then 480p, and no wrong preset name");

        // factory settings, S2 held at the start
        start(3'b010, 2);
        check(edge_mode == 0 && !aprof, "S2 at the start: factory settings");
        start(3'b010, 0);
        check(edge_mode == 0 && !aprof, "and they are still there at the next start");

        // a screen that only shows 720p, and the board's two buttons
        say("r", 0); save;
        press(1); repeat (10) press(1);
        check(page && line == 0, "the board's button reaches page 2");
        repeat (9) press(1);
        press(2);
        check(asking && res == 1, "DEFAULTS asks before it keeps another resolution");
        say("s", 0); repeat (200) @(negedge clk54);
        check(!busy, "a resolution nobody has confirmed is not saved");
        repeat (SECOND * 16) @(negedge clk54);
        check(!asking && res == 0, "and 720p comes back after 15 s");

        // a memory that always says busy
        dead = 1; say("s", 0); repeat (36000000) @(negedge clk54);
        check(!busy && !saved, "a memory that does not answer: given up, and not said to be saved");
        dead = 0; say("e", 2); save;
        check(saved, "and it works again if it comes back");
        start(3'b010, 0);
        check(edge_mode == 2 && res == 0, "with the right settings at the next start");
        $finish;
    end
endmodule
