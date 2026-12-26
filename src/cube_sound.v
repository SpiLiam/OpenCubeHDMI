// SPDX-FileCopyrightText: 2026 SpiLiam
// SPDX-License-Identifier: CERN-OHL-S-2.0
// Source: https://github.com/SpiLiam/OpenCubeHDMI
// The console's sound: three wires, 16 bits a side, highest bit first. A side is complete at the first bit clock after
// `side` has changed; `side` is 1 during the left one. Measures how many of our clocks 48 samples take (CTS, N=6144),
// with resolution-matched preload, a loading-screen bit_clock pause watchdog (prevents 20-bit CTS wrap), first-window
// discard, and a 0-DSP pop-free linear soft-mute ramp (bit-exact unity when gain == 16).
module cube_sound (
    input  wire        clk,
    input  wire        reset,
    input  wire [1:0]  res_in,
    input  wire        half,            // see hdmi_tx: only every other clock counts
    input  wire        mute,            // 1: smoothly ramp down to 0
    input  wire        bit_clock, side, bit_in,
    output reg         strobe,
    output reg  [15:0] left, right,
    output reg  [19:0] cts,
    output reg         aud_active
);
    function [19:0] cts_for_res(input [1:0] r);
        case (r)
            2'd0:    cts_for_res = 20'd74176;
            2'd2:    cts_for_res = 20'd178022;
            default: cts_for_res = 20'd148352;
        endcase
    endfunction

    // 0-DSP shift-add multiply split across 2 pipeline stages: (s * gain[4:0]) >>> 4, gain in [0..16]
    initial begin cts = 20'd148352; aud_active = 1'b0; end
    reg [2:0]  bc;
    reg [1:0]  sd, bi, res_s, res_prev;
    reg        rst_s /* synthesis syn_preserve = 1 */;
    reg        side_before;
    reg [15:0] shift, left_held, left_tmp, right_tmp;
    reg        load_pair, scale_v, pair_pulse;
    reg [5:0]  samples;
    reg [11:0] clocks_lo;
    reg [7:0]  clocks_hi;
    reg        clocks_c;
    reg        discard_first;
    reg [14:0] pause_cnt;
    reg [4:0]  gain;
    reg [3:0]  ramp_div;
    reg signed [20:0] l_lo, l_hi, r_lo, r_hi;
    reg signed [15:0] l_raw, r_raw;
    reg               g_unity;
    reg        other /* synthesis syn_preserve = 1 */ = 1'b0;
    reg        half_s /* synthesis syn_preserve = 1 */ = 1'b0;
    wire       tick = bc[1] && !bc[2];
    wire       inc  = !half_s || other;
    wire signed [20:0] ls = {{5{left_tmp[15]}},  left_tmp};
    wire signed [20:0] rs = {{5{right_tmp[15]}}, right_tmp};
    wire signed [20:0] l_sum = l_lo + l_hi;
    wire signed [20:0] r_sum = r_lo + r_hi;

    always @(posedge clk) begin
        half_s <= half;
        rst_s  <= reset;
        res_s  <= res_in;
        bc <= {bc[1:0], bit_clock}; sd <= {sd[0], side}; bi <= {bi[0], bit_in};
        res_prev   <= res_s;
        load_pair  <= 1'b0;
        scale_v    <= 1'b0;
        pair_pulse <= 1'b0;
        strobe     <= 1'b0;

        // Keep I2S data shift/latch registers outside rst_s/res_s to eliminate CE fanout paths.
        if (tick) begin
            shift       <= {shift[14:0], bi[1]};
            side_before <= sd[1];
            if (side_before && !sd[1]) left_held <= shift;
            if (!side_before && sd[1]) begin
                left_tmp  <= left_held;
                right_tmp <= shift;
            end
        end

        if (rst_s || res_s != res_prev) begin
            cts           <= cts_for_res(res_s);
            samples       <= 6'd0;
            clocks_lo     <= 12'd0;
            clocks_hi     <= 8'd0;
            clocks_c      <= 1'b0;
            discard_first <= 1'b1;
            pause_cnt     <= 15'd0;
            aud_active    <= 1'b0;
            if (rst_s) begin
                gain     <= 5'd16;
                ramp_div <= 4'd0;
            end
        end else begin
            if (tick) begin
                pause_cnt <= 15'd0;
                if (!side_before && sd[1]) load_pair <= 1'b1;
            end else if (pause_cnt != 15'd16384) begin
                pause_cnt <= pause_cnt + 15'd1;
            end else begin
                // >92-110 us without bit_clock (loading screen): prevent 20-bit CTS wrap.
                aud_active    <= 1'b0;
                samples       <= 6'd0;
                clocks_lo     <= 12'd0;
                clocks_hi     <= 8'd0;
                clocks_c      <= 1'b0;
                discard_first <= 1'b1;
            end

            // Stage 1: partial shift-add terms
            if (load_pair) begin
                aud_active <= 1'b1;
                l_raw      <= $signed(left_tmp);
                r_raw      <= $signed(right_tmp);
                g_unity    <= gain[4];
                l_lo       <= (gain[0] ? ls : 21'sd0) + (gain[1] ? (ls <<< 1) : 21'sd0);
                l_hi       <= (gain[2] ? (ls <<< 2) : 21'sd0) + (gain[3] ? (ls <<< 3) : 21'sd0);
                r_lo       <= (gain[0] ? rs : 21'sd0) + (gain[1] ? (rs <<< 1) : 21'sd0);
                r_hi       <= (gain[2] ? (rs <<< 2) : 21'sd0) + (gain[3] ? (rs <<< 3) : 21'sd0);
                scale_v    <= 1'b1;
                // Linear soft-mute ramp: step gain every 16 samples (full fade = 256 samples = 5.3 ms)
                if (ramp_div == 4'd15) begin
                    ramp_div <= 4'd0;
                    if (mute && gain != 5'd0)       gain <= gain - 5'd1;
                    else if (!mute && gain < 5'd16) gain <= gain + 5'd1;
                end else
                    ramp_div <= ramp_div + 4'd1;
            end
            // Stage 2: final sum (bit-exact raw sample when gain == 16)
            if (scale_v) begin
                left       <= g_unity ? l_raw : l_sum[19:4];
                right      <= g_unity ? r_raw : r_sum[19:4];
                strobe     <= 1'b1;
                pair_pulse <= 1'b1;
            end

            other     <= !other;
            clocks_lo <= clocks_lo + {11'd0, inc};
            clocks_c  <= inc && (&clocks_lo);
            clocks_hi <= clocks_hi + {7'd0, clocks_c};

            if (pair_pulse) begin
                samples <= samples == 6'd47 ? 6'd0 : samples + 6'd1;
                if (samples == 6'd47) begin
                    if (discard_first)
                        discard_first <= 1'b0;
                    else
                        cts <= {clocks_hi + {7'd0, clocks_c}, clocks_lo};
                    clocks_lo <= {11'd0, inc};
                    clocks_hi <= 8'd0;
                    clocks_c  <= 1'b0;
                end
            end
        end
    end
endmodule
