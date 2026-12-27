// SPDX-FileCopyrightText: 2026 SpiLiam
// SPDX-License-Identifier: CERN-OHL-S-2.0
// Source: https://github.com/SpiLiam/OpenCubeHDMI
// Zero-wire synthesizable GameCube Digital AV + I2S generator in clk54 (0 BSRAM, 0 DSP).
// Modes: 0=480p (525L, 2B/pt), 1=240p (263L, 4B/pt), 2=480i (525 half-line pairs w/ mid-line VS, 4B/pt),
//        3=240p262 (262L, 4B/pt).
// Audio: exact rational modulo-3375 NCO in clk54 (+192 -> 48.000 kHz, +128 -> 32.000 kHz, 0.000 ppm)
//        emitting left-justified 16-bit stereo triangle chime matching cube_sound.v.
module gc_synth (
    input  wire       clk54,
    input  wire       reset,
    input  wire [1:0] mode_sel,
    input  wire       aud_32k_sel,
    output reg  [7:0] data,
    output reg        csel,
    output reg        bit_clock,
    output reg        side,
    output reg        bit_in
);
    reg [1:0]  sub;
    reg [8:0]  half_pt;
    reg [10:0] half_line;
    reg [7:0]  frame_cnt;
    reg [1:0]  mode_q;

    wire is_480p = (mode_q == 2'd0);
    wire is_480i = (mode_q == 2'd2);
    wire [10:0] total_halves = (mode_q == 2'd1) ? 11'd526 : (mode_q == 2'd3) ? 11'd524 : 11'd1050;
    wire [9:0]  pt           = half_line[0] ? (10'd429 + {1'b0, half_pt}) : {1'b0, half_pt};
    wire [9:0]  line_num     = half_line[10:1];
    wire [9:0]  first_pt     = is_480p ? 10'd122 : 10'd119;
    wire [9:0]  first_line   = (is_480i && half_line >= 11'd552) ? 10'd281 : (is_480p ? 10'd36 : 10'd18);
    wire [9:0]  active_rows  = is_480p ? 10'd480 : 10'd240;
    wire [3:0]  sync_halves  = is_480p ? 4'd11   : 4'd6;

    wire in_vs1   = (half_line < {7'd0, sync_halves});
    wire in_vs2   = is_480i && (half_line >= 11'd525) && (half_line < (11'd525 + {7'd0, sync_halves}));
    wire synced   = in_vs1 || in_vs2;
    wire even_fld = is_480i && (half_line >= 11'd525);
    wire in_y     = (line_num >= first_line) && (line_num < first_line + active_rows);
    wire in_x     = (pt >= first_pt) && (pt < first_pt + 10'd720);
    wire active   = in_y && in_x;
    wire [9:0] col = pt - first_pt;
    wire [9:0] row = line_num - first_line;
    wire [9:0] row_full = is_480p ? row : {row[8:0], 1'b0};

    reg [7:0] py, pcb, pcr;
    wire [2:0] bar = (col < 10'd90) ? 3'd0 : (col < 10'd180) ? 3'd1 : (col < 10'd270) ? 3'd2 :
                     (col < 10'd360) ? 3'd3 : (col < 10'd450) ? 3'd4 : (col < 10'd540) ? 3'd5 :
                     (col < 10'd630) ? 3'd6 : 3'd7;
    wire border = (col == 10'd0) || (col == 10'd719) || (row == 10'd0) || (row == active_rows - 10'd1);
    wire [7:0] diag = col[7:0] + row_full[7:0] + frame_cnt;
    always @(*) begin
        pcb = 8'd128; pcr = 8'd128;
        if (border) begin
            py = 8'd235;
        end else if (row_full < 10'd120) begin
            case (bar)
                3'd0: begin py = 8'd235; pcb = 8'd128; pcr = 8'd128; end
                3'd1: begin py = 8'd210; pcb = 8'd16;  pcr = 8'd146; end
                3'd2: begin py = 8'd170; pcb = 8'd166; pcr = 8'd16;  end
                3'd3: begin py = 8'd145; pcb = 8'd54;  pcr = 8'd34;  end
                3'd4: begin py = 8'd106; pcb = 8'd202; pcr = 8'd222; end
                3'd5: begin py = 8'd81;  pcb = 8'd90;  pcr = 8'd240; end
                3'd6: begin py = 8'd41;  pcb = 8'd240; pcr = 8'd110; end
                default: begin py = 8'd16; pcb = 8'd128; pcr = 8'd128; end
            endcase
        end else if (row_full < 10'd360) begin
            py  = 8'd16 + col[9:2] + (col[9:2] >> 3);
            if (diag[5:0] < 6'd8) py = 8'd235;
            pcb = 8'd96 + frame_cnt[5:0];
            pcr = 8'd160 - frame_cnt[5:0];
        end else begin
            py  = (col[4] ^ row_full[4]) ? 8'd220 : 8'd40;
        end
    end

    wire [7:0] blank_c = 8'h80 | ((pt < 10'd62) ? 8'h00 : 8'h10) | (synced ? 8'h00 : 8'h20)
                       | (even_fld ? 8'h40 : 8'h00) | (is_480p ? 8'h01 : 8'h00);
    wire [7:0] pix_c   = col[0] ? pcr : pcb;
    wire       last_sub = is_480p ? (sub == 2'd1) : (sub == 2'd3);
    wire       csel_w   = pt[0] ^ first_pt[0]; // column 0 always csel=0 (blue)

    always @(posedge clk54) begin
        if (reset) begin
            sub <= 2'd0; half_pt <= 9'd0; half_line <= 11'd0; frame_cnt <= 8'd0;
            mode_q <= mode_sel; data <= 8'd0; csel <= 1'b0;
        end else begin
            csel <= csel_w;
            if (!active)
                data <= (sub == 2'd0) ? 8'd0 : (sub == (is_480p ? 2'd1 : 2'd2)) ? blank_c : 8'd0;
            else
                data <= (sub == 2'd0) ? py : (sub == (is_480p ? 2'd1 : 2'd2)) ? pix_c : 8'd0;

            if (last_sub) begin
                sub <= 2'd0;
                if (half_pt == 9'd428) begin
                    half_pt <= 9'd0;
                    if (half_line + 11'd1 >= total_halves) begin
                        half_line <= 11'd0;
                        frame_cnt <= frame_cnt + 8'd1;
                        mode_q    <= mode_sel;
                    end else
                        half_line <= half_line + 11'd1;
                end else
                    half_pt <= half_pt + 9'd1;
            end else
                sub <= sub + 2'd1;
        end
    end

    // Exact rational modulo-3375 audio NCO in clk54:
    //   BCLK toggle rate = 2 * 32 * fs:
    //     48 kHz -> 3.072 MHz = 54 MHz * 192 / 3375
    //     32 kHz -> 2.048 MHz = 54 MHz * 128 / 3375
    reg [12:0] nco;
    reg [4:0]  bit_idx;
    reg [15:0] tri_l, tri_r;
    reg        dir_l, dir_r;
    wire [12:0] nco_step = aud_32k_sel ? 13'd128 : 13'd192;
    wire [12:0] nco_sum  = nco + nco_step;
    always @(posedge clk54) begin
        if (reset) begin
            nco <= 13'd0; bit_clock <= 1'b0; side <= 1'b1; bit_in <= 1'b0;
            bit_idx <= 5'd0; tri_l <= 16'd0; tri_r <= 16'd0; dir_l <= 1'b0; dir_r <= 1'b0;
        end else begin
            if (nco_sum >= 13'd3375) begin
                nco       <= nco_sum - 13'd3375;
                bit_clock <= !bit_clock;
                if (bit_clock) begin
                    side   <= (bit_idx < 5'd16);
                    bit_in <= (bit_idx < 5'd16) ? tri_l[15 - bit_idx[3:0]] : tri_r[15 - bit_idx[3:0]];
                    if (bit_idx == 5'd31) begin
                        bit_idx <= 5'd0;
                        if (!dir_l) begin
                            if (tri_l > 16'd28000 && !tri_l[15]) dir_l <= 1'b1;
                            else tri_l <= tri_l + 16'd512;
                        end else begin
                            if ($signed(tri_l) < -16'sd28000) dir_l <= 1'b0;
                            else tri_l <= tri_l - 16'd512;
                        end
                        if (!dir_r) begin
                            if (tri_r > 16'd28000 && !tri_r[15]) dir_r <= 1'b1;
                            else tri_r <= tri_r + 16'd768;
                        end else begin
                            if ($signed(tri_r) < -16'sd28000) dir_r <= 1'b0;
                            else tri_r <= tri_r - 16'd768;
                        end
                    end else
                        bit_idx <= bit_idx + 5'd1;
                end
            end else
                nco <= nco_sum;
        end
    end
endmodule
