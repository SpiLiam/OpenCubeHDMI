// SPDX-FileCopyrightText: 2026 SpiLiam
// SPDX-License-Identifier: CERN-OHL-S-2.0
// Source: https://github.com/SpiLiam/OpenCubeHDMI
`timescale 1ns/1ps
// Verifies src/flash_cfg.v against a behavioral W25Q64 NOR Flash model (2x4 KB sectors, WREN, AND-only program,
// 4 KB erase to 0xFF, RDSR WIP polling): empty boot, save+reboot, 256-slot ping-pong rollover, power-loss recovery,
// and single-bit CRC corruption fallback.
module bench_flash;
    reg clk54 = 1'b0;
    always #9.259 clk54 = !clk54;

    reg        reset = 1'b1;
    reg        save_req = 1'b0;
    reg [79:0] save_data = 80'd0;
    wire       boot_done, load_valid, busy, save_done;
    wire [79:0] load_data;
    wire       cs_n, sclk, mosi;
    reg        miso = 1'b1;

    flash_cfg dut (
        clk54, reset, save_req, save_data,
        boot_done, load_valid, load_data, busy, save_done,
        cs_n, sclk, mosi, miso
    );

    // Behavioral W25Q64 (only the 8 KB at 0x7FE000..0x7FFFFF)
    reg [7:0]  mem [0:8191];
    reg        wren = 1'b0;
    reg [3:0]  wip_cnt = 4'd0;
    reg [7:0]  cmd = 8'h00;
    reg [23:0] addr = 24'd0;
    reg [3:0]  bc = 4'd0;
    reg [7:0]  sh_in = 8'h00;
    reg [7:0]  sh_out = 8'hFF;
    reg [2:0]  byte_pos = 3'd0;
    reg        abort_prog = 1'b0;
    reg [4:0]  prog_bytes = 5'd0;
    integer    erases = 0;

    integer i;
    initial begin
        for (i = 0; i < 8192; i = i + 1) mem[i] = 8'hFF;
    end

    always @(negedge cs_n) begin
        bc       <= 4'd0;
        byte_pos <= 3'd0;
        cmd      <= 8'h00;
        addr     <= 24'd0;
        sh_in    <= 8'h00;
        sh_out   <= 8'hFF;
        miso     <= 1'b1;
        prog_bytes <= 5'd0;
    end

    always @(posedge cs_n) begin
        miso <= 1'b1;
        if (cmd == 8'h20 && wren) begin
            erases = erases + 1;
            if (addr >= 24'h7FE000 && addr < 24'h7FF000)
                for (i = 0; i < 4096; i = i + 1) mem[i] = 8'hFF;
            else if (addr >= 24'h7FF000 && addr < 24'h800000)
                for (i = 4096; i < 8192; i = i + 1) mem[i] = 8'hFF;
            wren    <= 1'b0;
            wip_cnt <= 4'd3;
        end else if (cmd == 8'h02 && wren) begin
            wren    <= 1'b0;
            wip_cnt <= 4'd2;
        end
    end

    always @(posedge sclk) if (!cs_n) begin
        sh_in <= {sh_in[6:0], mosi};
        if (bc == 4'd7) begin
            bc <= 4'd0;
            if (byte_pos == 3'd0) begin
                cmd <= {sh_in[6:0], mosi};
                byte_pos <= 3'd1;
                if ({sh_in[6:0], mosi} == 8'h06) wren <= 1'b1;
                if ({sh_in[6:0], mosi} == 8'h05) begin
                    sh_out <= {7'd0, wip_cnt != 4'd0};
                    if (wip_cnt != 4'd0) wip_cnt <= wip_cnt - 4'd1;
                end
            end else if (cmd == 8'h05) begin
                sh_out <= {7'd0, wip_cnt != 4'd0};
                if (wip_cnt != 4'd0) wip_cnt <= wip_cnt - 4'd1;
            end else if (byte_pos <= 3'd3) begin
                addr <= {addr[15:0], sh_in[6:0], mosi};
                byte_pos <= byte_pos + 3'd1;
                if (byte_pos == 3'd3 && cmd == 8'h03) begin
                    sh_out <= mem[({addr[15:0], sh_in[6:0], mosi}) - 24'h7FE000];
                end
            end else begin
                if (cmd == 8'h03) begin
                    addr   <= addr + 24'd1;
                    sh_out <= mem[(addr + 24'd1) - 24'h7FE000];
                end else if (cmd == 8'h02 && wren) begin
                    if (!(abort_prog && prog_bytes >= 5'd12))
                        mem[addr - 24'h7FE000] <= mem[addr - 24'h7FE000] & {sh_in[6:0], mosi};
                    addr       <= addr + 24'd1;
                    prog_bytes <= prog_bytes + 5'd1;
                end
            end
        end else begin
            bc <= bc + 4'd1;
        end
    end

    always @(negedge sclk) if (!cs_n) begin
        miso <= sh_out[7 - bc[2:0]];
    end

    integer fail = 0;
    task check(input cond, input [511:0] msg);
        begin
            if (!cond) begin $display("BAD  %0s", msg); fail = fail + 1; end
            else $display("ok   %0s", msg);
        end
    endtask

    task reboot;
        begin
            reset = 1'b1; repeat (8) @(posedge clk54);
            reset = 1'b0;
            wait (boot_done === 1'b1);
            repeat (4) @(posedge clk54);
        end
    endtask

    task do_save(input [79:0] d);
        begin
            save_data = d;
            save_req  = 1'b1;
            @(posedge clk54);
            save_req  = 1'b0;
            wait (save_done === 1'b1);
            repeat (4) @(posedge clk54);
        end
    endtask

    integer k;
    reg [79:0] p1, p2, p3;
    initial begin
        p1 = 80'hA5_3C_7E_12_34_56_78_9A_BC_DE;
        p2 = 80'h12_34_56_78_9A_BC_DE_F0_11_22;
        p3 = 80'hFE_DC_BA_98_76_54_32_10_55_AA;

        // 1. Empty flash boot
        reboot;
        check(boot_done && !load_valid, "flash empty boot -> load_valid=0");

        // 2. Save config #1 and reboot
        do_save(p1);
        reboot;
        check(load_valid && load_data == p1, "flash save & reload exact 80-bit match");

        // 3. Corrupt latest slot with 1-bit flip -> must fall back to previous valid slot
        do_save(p2);
        mem[16 + 5] = mem[16 + 5] ^ 8'h01; // flip LSB in payload byte (0x78 -> 0x79)
        reboot;
        check(load_valid && load_data == p1, "flash CRC rejects corrupted slot & falls back");

        // 4. Simulate power-loss mid-program (missing commit 0x5A) -> falls back to previous valid slot
        abort_prog = 1'b1;
        do_save(p3);
        abort_prog = 1'b0;
        reboot;
        check(load_valid && load_data == p1, "flash power-loss mid-program falls back safely");

        // 5. Fill Sector 0 completely (slots 0..2 already written by tests 2-4 -> 253 more fill 3..255, 254th erases Sector 1)
        for (k = 0; k < 254; k = k + 1) begin
            do_save(80'h5500_0000_0000_0000_0000 | k[79:0]);
        end
        check(erases == 1, "flash ping-pong rollover erased Sector 1");
        do_save(p3);
        reboot;
        check(load_valid && load_data == p3, "flash reload after Sector 0 -> Sector 1 rollover");

        if (fail != 0) $display("FAIL %0d flash checks", fail);
        else $display("ALL FLASH CHECKS PASSED");
        $finish;
    end

    initial begin #100000000 $display("BAD  flash timeout st=%0d scan=%0d/%0d", dut.st, dut.scan_sec, dut.scan_slot); $finish; end
endmodule
