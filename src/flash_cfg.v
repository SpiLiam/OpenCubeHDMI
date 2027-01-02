// SPDX-FileCopyrightText: 2026 SpiLiam
// SPDX-License-Identifier: CERN-OHL-S-2.0
// Source: https://github.com/SpiLiam/OpenCubeHDMI
// Non-volatile SPI NOR Flash settings store in clk54 (Tang Primer 25K 8 MB QSPI NOR Flash).
// Uses dual 4 KB ping-pong sectors (0x7FE000 & 0x7FF000) with 16-byte append-only records:
//   [0]    Magic 0xC5
//   [1]    {4'h1, gen[3:0]}
//   [2:11] 80-bit payload (MSB first)
//   [12]   Reserved 0x00
//   [13:14] CRC-16-CCITT (poly 0x1021, init 0xFFFF) over bytes 0..12
//   [15]   Commit sentinel 0x5A (programmed last -> power-loss safe)
// If miso stays high (empty/unconnected flash), each sector stops on slot 0 byte 0xFF (<15 us boot).
module flash_cfg (
    input  wire        clk54,
    input  wire        reset,
    input  wire        save_req,
    input  wire [79:0] save_data,
    output reg         boot_done,
    output reg         load_valid,
    output reg  [79:0] load_data,
    output reg         busy,
    output reg         save_done,
    output reg         cs_n,
    output reg         sclk,
    output reg         mosi,
    input  wire        miso
);
    localparam [11:0] SEC0_BASE = 12'h7FE;
    localparam [11:0] SEC1_BASE = 12'h7FF;

    // 16-bit CRC-16-CCITT helper (MSB-first, one byte at a time)
    function [15:0] crc16_byte(input [15:0] crc_in, input [7:0] data);
        integer i;
        reg [15:0] c;
        begin
            c = crc_in ^ {data, 8'h00};
            for (i = 0; i < 8; i = i + 1)
                c = c[15] ? ((c << 1) ^ 16'h1021) : (c << 1);
            crc16_byte = c;
        end
    endfunction

    localparam [4:0]
        ST_BOOT_CMD   = 5'd0,
        ST_BOOT_BYTE  = 5'd1,
        ST_BOOT_CHECK = 5'd2,
        ST_IDLE       = 5'd3,
        ST_ER_WREN    = 5'd4,
        ST_ER_CMD     = 5'd5,
        ST_ER_WAIT    = 5'd6,
        ST_ER_POLL    = 5'd7,
        ST_PG_WREN    = 5'd8,
        ST_PG_CMD     = 5'd9,
        ST_PG_WAIT    = 5'd10,
        ST_PG_POLL    = 5'd11,
        ST_XFER       = 5'd12,
        ST_DONE_GAP   = 5'd13,
        ST_ER_START   = 5'd14,
        ST_PG_START   = 5'd15,
        ST_PG_NEXT    = 5'd16,
        ST_CRC_STEP   = 5'd17;

    reg [4:0]  st, ret_st;
    reg [1:0]  spi_ph;
    reg [2:0]  bit_cnt;
    reg [7:0]  tx_byte, rx_byte;
    reg [1:0]  miso_s;
    reg [3:0]  gap_cnt;

    reg        scan_sec;
    reg [7:0]  scan_slot;
    reg [4:0]  byte_idx;
    reg [7:0]  hdr_bytes [0:15];
    reg [15:0] crc_acc;
    reg [4:0]  crc_idx;

    reg        have_best;
    reg        best_sec;
    reg [3:0]  best_gen;
    reg [7:0]  best_slot;
    reg [8:0]  sec0_free, sec1_free;
    reg        sec0_done_free, sec1_done_free;

    reg        cur_sec;
    reg [3:0]  cur_gen;
    reg [8:0]  next_slot;
    reg [79:0] prog_data;
    reg [7:0]  prog_buf [0:15];
    reg [2:0]  cmd_step; // 0..4 for cmd + 24-bit addr (+ read dummy)
    reg        need_prog_after_erase;
    reg        save_pend;
    reg [25:0] waited;                  // since the save began: a memory that does not answer must not hold us for ever

    wire [11:0] scan_base = scan_sec ? SEC1_BASE : SEC0_BASE;
    wire [11:0] cur_base  = cur_sec  ? SEC1_BASE : SEC0_BASE;
    wire [3:0]  cand_gen  = hdr_bytes[1][3:0];
    wire [3:0]  gen_diff  = cand_gen - best_gen;
    wire        cand_ok   = (hdr_bytes[0] == 8'hC5) && (hdr_bytes[1][7:4] == 4'h1)
                         && (hdr_bytes[15] == 8'h5A) && (crc_acc == {hdr_bytes[13], hdr_bytes[14]});
    wire        cand_newer = !have_best
                          || ((gen_diff != 4'd0) && !gen_diff[3])
                          || ((gen_diff == 4'd0) && (scan_sec == best_sec) && (scan_slot > best_slot));

    integer k;
    task start_xfer(input [7:0] b, input [4:0] next_state);
        begin
            tx_byte <= b;
            rx_byte <= 8'h00;
            bit_cnt <= 3'd7;
            spi_ph  <= 2'd0;
            ret_st  <= next_state;
            st      <= ST_XFER;
        end
    endtask

    always @(posedge clk54) begin
        miso_s <= {miso_s[0], miso};
        save_done <= 1'b0;
        if (reset) begin
            st             <= ST_BOOT_CMD;
            ret_st         <= ST_IDLE;
            spi_ph         <= 2'd0;
            cs_n           <= 1'b1;
            sclk           <= 1'b0;
            mosi           <= 1'b0;
            boot_done      <= 1'b0;
            load_valid     <= 1'b0;
            load_data      <= 80'd0;
            busy           <= 1'b1;
            scan_sec       <= 1'b0;
            scan_slot      <= 8'd0;
            byte_idx       <= 5'd0;
            cmd_step       <= 3'd0;
            have_best      <= 1'b0;
            best_sec       <= 1'b0;
            best_gen       <= 4'd0;
            best_slot      <= 8'd0;
            sec0_free      <= 9'd0;
            sec1_free      <= 9'd0;
            sec0_done_free <= 1'b0;
            sec1_done_free <= 1'b0;
            cur_sec        <= 1'b0;
            cur_gen        <= 4'd0;
            next_slot      <= 9'd0;
            save_pend      <= 1'b0;
            waited         <= 26'd0;
            gap_cnt        <= 4'd0;
            crc_acc        <= 16'hFFFF;
            crc_idx        <= 5'd0;
            need_prog_after_erase <= 1'b0;
        end else begin
            if (save_req) begin
                prog_data <= save_data;
                save_pend <= 1'b1;
            end
            waited <= st == ST_IDLE || !boot_done ? 26'd0 : waited + 26'd1;
            case (st)
                // ---------------- SPI Mode 0 byte shifter (SCLK = clk54/4 = 13.5 MHz)
                ST_XFER: begin
                    case (spi_ph)
                        2'd0: begin
                            sclk   <= 1'b0;
                            mosi   <= tx_byte[bit_cnt];
                            spi_ph <= 2'd1;
                        end
                        2'd1: begin
                            spi_ph <= 2'd2;
                        end
                        2'd2: begin
                            sclk             <= 1'b1;
                            rx_byte[bit_cnt] <= miso_s[1];
                            spi_ph           <= 2'd3;
                        end
                        default: begin
                            sclk   <= 1'b0;
                            spi_ph <= 2'd0;
                            if (bit_cnt == 3'd0) st <= ret_st;
                            else bit_cnt <= bit_cnt - 3'd1;
                        end
                    endcase
                end

                ST_DONE_GAP: begin
                    cs_n <= 1'b1;
                    sclk <= 1'b0;
                    if (gap_cnt == 4'd8) begin
                        gap_cnt <= 4'd0;
                        st      <= ret_st;
                    end else
                        gap_cnt <= gap_cnt + 4'd1;
                end

                // ---------------- Boot scan: Sector 0 (0x7FE000) then Sector 1 (0x7FF000)
                ST_BOOT_CMD: begin
                    cs_n <= 1'b0;
                    case (cmd_step)
                        3'd0: begin cmd_step <= 3'd1; start_xfer(8'h03, ST_BOOT_CMD); end
                        3'd1: begin cmd_step <= 3'd2; start_xfer(scan_base[11:4], ST_BOOT_CMD); end
                        3'd2: begin cmd_step <= 3'd3; start_xfer({scan_base[3:0], scan_slot[7:4]}, ST_BOOT_CMD); end
                        3'd3: begin cmd_step <= 3'd4; start_xfer({scan_slot[3:0], 4'h0}, ST_BOOT_CMD); end
                        default: begin
                            cmd_step <= 3'd0;
                            byte_idx <= 5'd0;
                            crc_acc  <= 16'hFFFF;
                            start_xfer(8'h00, ST_BOOT_BYTE);
                        end
                    endcase
                end

                ST_BOOT_BYTE: begin
                    hdr_bytes[byte_idx[3:0]] <= rx_byte;
                    if (byte_idx == 5'd0 && rx_byte == 8'hFF) begin
                        // First free slot found -> stop scanning this sector immediately!
                        if (!scan_sec) begin
                            sec0_free      <= {1'b0, scan_slot};
                            sec0_done_free <= 1'b1;
                            scan_sec       <= 1'b1;
                            scan_slot      <= 8'd0;
                            ret_st         <= ST_BOOT_CMD;
                            st             <= ST_DONE_GAP;
                        end else begin
                            sec1_free      <= {1'b0, scan_slot};
                            sec1_done_free <= 1'b1;
                            ret_st         <= ST_BOOT_CHECK;
                            st             <= ST_DONE_GAP;
                        end
                    end else begin
                        if (byte_idx < 5'd13)
                            crc_acc <= crc16_byte(crc_acc, rx_byte);
                        if (byte_idx == 5'd15) begin
                            st <= ST_BOOT_CHECK;
                            byte_idx <= 5'd16; // flag: finished reading full slot
                        end else begin
                            byte_idx <= byte_idx + 5'd1;
                            start_xfer(8'h00, ST_BOOT_BYTE);
                        end
                    end
                end

                ST_BOOT_CHECK: begin
                    cs_n <= 1'b1;
                    if (byte_idx == 5'd16) begin
                        // Full 16-byte record just read
                        byte_idx <= 5'd0;
                        if (cand_ok && cand_newer) begin
                            have_best  <= 1'b1;
                            best_sec   <= scan_sec;
                            best_gen   <= cand_gen;
                            best_slot  <= scan_slot;
                            load_valid <= 1'b1;
                            load_data  <= {hdr_bytes[2], hdr_bytes[3], hdr_bytes[4], hdr_bytes[5], hdr_bytes[6],
                                           hdr_bytes[7], hdr_bytes[8], hdr_bytes[9], hdr_bytes[10], hdr_bytes[11]};
                        end
                        if (scan_slot == 8'd255) begin
                            if (!scan_sec) begin
                                sec0_free      <= 9'd256;
                                sec0_done_free <= 1'b1;
                                scan_sec       <= 1'b1;
                                scan_slot      <= 8'd0;
                                ret_st         <= ST_BOOT_CMD;
                                st             <= ST_DONE_GAP;
                            end else begin
                                sec1_free      <= 9'd256;
                                sec1_done_free <= 1'b1;
                                byte_idx       <= 5'd0;
                                st             <= ST_BOOT_CHECK; // finalize next cycle
                            end
                        end else begin
                            scan_slot <= scan_slot + 8'd1;
                            ret_st    <= ST_BOOT_CMD;
                            st        <= ST_DONE_GAP;
                        end
                    end else begin
                        // Boot scan complete: select active sector, gen, and next_slot
                        boot_done <= 1'b1;
                        busy      <= 1'b0;
                        if (have_best) begin
                            cur_sec   <= best_sec;
                            cur_gen   <= best_gen;
                            next_slot <= best_sec ? sec1_free : sec0_free;
                        end else if (sec0_free < 9'd256) begin
                            cur_sec   <= 1'b0;
                            cur_gen   <= 4'd0;
                            next_slot <= sec0_free;
                        end else if (sec1_free < 9'd256) begin
                            cur_sec   <= 1'b1;
                            cur_gen   <= 4'd0;
                            next_slot <= sec1_free;
                        end else begin
                            cur_sec   <= 1'b0;
                            cur_gen   <= 4'd0;
                            next_slot <= 9'd256;
                        end
                        st <= ST_IDLE;
                    end
                end

                // ---------------- Idle: wait for save request
                ST_IDLE: begin
                    cs_n <= 1'b1;
                    sclk <= 1'b0;
                    busy <= 1'b0;
                    if (save_pend) begin
                        save_pend <= 1'b0;
                        busy      <= 1'b1;
                        cmd_step  <= 3'd0;
                        if (next_slot == 9'd256) begin
                            // Ping-pong rollover: erase the other sector and advance gen
                            cur_sec               <= !cur_sec;
                            cur_gen               <= cur_gen + 4'd1;
                            next_slot             <= 9'd0;
                            need_prog_after_erase <= 1'b1;
                            st                    <= ST_ER_WREN;
                        end else begin
                            need_prog_after_erase <= 1'b0;
                            crc_acc               <= 16'hFFFF;
                            crc_idx               <= 5'd0;
                            prog_buf[0]  <= 8'hC5;
                            prog_buf[1]  <= {4'h1, cur_gen};
                            prog_buf[2]  <= prog_data[79:72];
                            prog_buf[3]  <= prog_data[71:64];
                            prog_buf[4]  <= prog_data[63:56];
                            prog_buf[5]  <= prog_data[55:48];
                            prog_buf[6]  <= prog_data[47:40];
                            prog_buf[7]  <= prog_data[39:32];
                            prog_buf[8]  <= prog_data[31:24];
                            prog_buf[9]  <= prog_data[23:16];
                            prog_buf[10] <= prog_data[15:8];
                            prog_buf[11] <= prog_data[7:0];
                            prog_buf[12] <= 8'h00;
                            prog_buf[15] <= 8'h5A;
                            st           <= ST_CRC_STEP;
                        end
                    end
                end

                // Prepare 16-byte record + CRC-16-CCITT (1 byte per clk54, zero timing pressure)
                ST_CRC_STEP: begin
                    if (crc_idx < 5'd13) begin
                        crc_acc <= crc16_byte(crc_acc, prog_buf[crc_idx[3:0]]);
                        crc_idx <= crc_idx + 5'd1;
                    end else begin
                        prog_buf[13] <= crc_acc[15:8];
                        prog_buf[14] <= crc_acc[7:0];
                        cmd_step     <= 3'd0;
                        st           <= ST_PG_WREN;
                    end
                end

                // ---------------- 4 KB Sector Erase: WREN (0x06) -> SE (0x20) -> RDSR (0x05)
                ST_ER_WREN: begin
                    cs_n    <= 1'b0;
                    tx_byte <= 8'h06; rx_byte <= 8'h00; bit_cnt <= 3'd7; spi_ph <= 2'd0;
                    ret_st  <= ST_ER_START;
                    st      <= ST_XFER;
                end

                ST_ER_START: begin
                    cs_n <= 1'b1;
                    if (gap_cnt == 4'd8) begin
                        gap_cnt  <= 4'd0;
                        cmd_step <= 3'd0;
                        st       <= ST_ER_CMD;
                    end else
                        gap_cnt <= gap_cnt + 4'd1;
                end

                ST_ER_CMD: begin
                    cs_n <= 1'b0;
                    case (cmd_step)
                        3'd0: begin cmd_step <= 3'd1; start_xfer(8'h20, ST_ER_CMD); end
                        3'd1: begin cmd_step <= 3'd2; start_xfer(cur_base[11:4], ST_ER_CMD); end
                        3'd2: begin cmd_step <= 3'd3; start_xfer({cur_base[3:0], 4'h0}, ST_ER_CMD); end
                        default: begin cmd_step <= 3'd0; start_xfer(8'h00, ST_ER_WAIT); end
                    endcase
                end

                ST_ER_WAIT: begin
                    cs_n <= 1'b1;
                    if (gap_cnt == 4'd8) begin
                        gap_cnt <= 4'd0;
                        cs_n    <= 1'b0;
                        start_xfer(8'h05, ST_ER_POLL);
                    end else
                        gap_cnt <= gap_cnt + 4'd1;
                end

                ST_ER_POLL: begin
                    if (cmd_step == 3'd0) begin
                        cmd_step <= 3'd1;
                        start_xfer(8'h00, ST_ER_POLL);
                    end else begin
                        cmd_step <= 3'd0;
                        if (rx_byte[0]) begin
                            // WIP=1: keep polling, up to 0.6 s (0.4 s at most for a sector, says the maker)
                            st <= ST_ER_WAIT;
                            if (waited[25]) begin      // the next save tries again, still away from the last good record
                                cs_n <= 1'b1; cur_sec <= !cur_sec; cur_gen <= cur_gen - 4'd1; next_slot <= 9'd256; st <= ST_IDLE;
                            end
                        end else begin
                            cs_n <= 1'b1;
                            // Sector erased -> build & program record at slot 0
                            crc_acc      <= 16'hFFFF;
                            crc_idx      <= 5'd0;
                            prog_buf[0]  <= 8'hC5;
                            prog_buf[1]  <= {4'h1, cur_gen};
                            prog_buf[2]  <= prog_data[79:72];
                            prog_buf[3]  <= prog_data[71:64];
                            prog_buf[4]  <= prog_data[63:56];
                            prog_buf[5]  <= prog_data[55:48];
                            prog_buf[6]  <= prog_data[47:40];
                            prog_buf[7]  <= prog_data[39:32];
                            prog_buf[8]  <= prog_data[31:24];
                            prog_buf[9]  <= prog_data[23:16];
                            prog_buf[10] <= prog_data[15:8];
                            prog_buf[11] <= prog_data[7:0];
                            prog_buf[12] <= 8'h00;
                            prog_buf[15] <= 8'h5A;
                            st           <= ST_CRC_STEP;
                        end
                    end
                end

                // ---------------- 16-byte Page Program: WREN (0x06) -> PP (0x02) -> RDSR (0x05)
                ST_PG_WREN: begin
                    cs_n    <= 1'b0;
                    tx_byte <= 8'h06; rx_byte <= 8'h00; bit_cnt <= 3'd7; spi_ph <= 2'd0;
                    ret_st  <= ST_PG_START;
                    st      <= ST_XFER;
                end

                ST_PG_START: begin
                    cs_n <= 1'b1;
                    if (gap_cnt == 4'd8) begin
                        gap_cnt  <= 4'd0;
                        cmd_step <= 3'd0;
                        byte_idx <= 5'd0;
                        st       <= ST_PG_CMD;
                    end else
                        gap_cnt <= gap_cnt + 4'd1;
                end

                ST_PG_CMD: begin
                    cs_n <= 1'b0;
                    case (cmd_step)
                        3'd0: begin cmd_step <= 3'd1; start_xfer(8'h02, ST_PG_CMD); end
                        3'd1: begin cmd_step <= 3'd2; start_xfer(cur_base[11:4], ST_PG_CMD); end
                        3'd2: begin cmd_step <= 3'd3; start_xfer({cur_base[3:0], next_slot[7:4]}, ST_PG_CMD); end
                        default: begin
                            cmd_step <= 3'd0;
                            byte_idx <= 5'd0;
                            start_xfer({next_slot[3:0], 4'h0}, ST_PG_NEXT);
                        end
                    endcase
                end

                ST_PG_NEXT: begin
                    if (byte_idx < 5'd16) begin
                        byte_idx <= byte_idx + 5'd1;
                        start_xfer(prog_buf[byte_idx[3:0]], ST_PG_NEXT);
                    end else begin
                        cs_n    <= 1'b1;
                        gap_cnt <= 4'd0;
                        st      <= ST_PG_WAIT;
                    end
                end

                ST_PG_WAIT: begin
                    cs_n <= 1'b1;
                    if (gap_cnt == 4'd8) begin
                        gap_cnt  <= 4'd0;
                        cmd_step <= 3'd0;
                        cs_n     <= 1'b0;
                        start_xfer(8'h05, ST_PG_POLL);
                    end else
                        gap_cnt <= gap_cnt + 4'd1;
                end

                ST_PG_POLL: begin
                    if (cmd_step == 3'd0) begin
                        cmd_step <= 3'd1;
                        start_xfer(8'h00, ST_PG_POLL);
                    end else begin
                        cmd_step <= 3'd0;
                        if (rx_byte[0]) begin
                            st <= ST_PG_WAIT;
                            if (waited[25]) begin cs_n <= 1'b1; next_slot <= next_slot + 9'd1; st <= ST_IDLE; end  // this place may be half written
                        end else begin
                            cs_n      <= 1'b1;
                            next_slot <= next_slot + 9'd1;
                            save_done <= 1'b1;
                            busy      <= 1'b0;
                            st        <= ST_IDLE;
                        end
                    end
                end

                default: st <= ST_IDLE;
            endcase
        end
    end
endmodule
