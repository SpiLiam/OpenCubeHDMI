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
    output reg         aud_active,
    output reg         aud_32k          // 1 when 32 kHz audio detected (N=4096, 32-sample ACR window)
);
    function [19:0] cts_for_res(input [1:0] r);
        case (r)
            2'd0:    cts_for_res = 20'd74176;
            2'd2:    cts_for_res = 20'd178022;
            default: cts_for_res = 20'd148352;
        endcase
    endfunction

    // 0-DSP shift-add multiply split across 2 pipeline stages: (s * gain[4:0]) >>> 4, gain in [0..16]
    initial begin cts = 20'd148352; aud_active = 1'b0; aud_32k = 1'b0; end
    reg [2:0]  bc;
    reg [1:0]  sd, bi, res_s, res_prev;
    reg        rst_s /* synthesis syn_preserve = 1 */;
    reg        rst_s_d;
    reg        sound_rst /* synthesis syn_preserve = 1 */;
    reg        side_before;
    reg [15:0] shift, left_held, left_tmp, right_tmp;
    reg        load_pair, scale_v1, scale_v2, scale_v3, pair_pulse;
    reg [5:0]  samples;
    reg [12:0] samp_clks;
    reg [2:0]  rate_streak;
    reg        samp_seen, rate_det_32k;
    reg [11:0] clocks_lo;
    reg [7:0]  clocks_hi;
    reg        clocks_c;
    reg        discard_first;
    reg [14:0] pause_cnt;
    reg [4:0]  gain;
    reg [3:0]  ramp_div;
    reg signed [15:0] l_p0, r_p0;
    reg signed [16:0] l_p1, r_p1;
    reg signed [17:0] l_p2, r_p2;
    reg signed [18:0] l_p3, r_p3;
    reg signed [20:0] l_lo, l_hi, r_lo, r_hi;
    reg signed [20:0] l_acc, r_acc;
    reg signed [15:0] l_raw1, r_raw1, l_raw2, r_raw2, l_raw, r_raw;
    reg               g_unity1, g_unity2, g_unity;
    reg        other /* synthesis syn_preserve = 1 */ = 1'b0;
    reg        half_s /* synthesis syn_preserve = 1 */ = 1'b0;
    wire       tick = bc[1] && !bc[2];
    wire       inc  = !half_s || other;
    wire [12:0] rate_thresh = (res_s == 2'd0) ? 13'd1920 : (res_s == 2'd2) ? 13'd4608 : 13'd3840;
    wire [5:0]  acr_wrap    = aud_32k ? 6'd31 : 6'd47;
    wire signed [20:0] l_rnd = l_acc + 21'sd8;
    wire signed [20:0] r_rnd = r_acc + 21'sd8;

    always @(posedge clk) begin
        half_s <= half;
        rst_s  <= reset;
        res_s  <= res_in;
        bc <= {bc[1:0], bit_clock}; sd <= {sd[0], side}; bi <= {bi[0], bit_in};
        res_prev   <= res_s;
        rst_s_d    <= rst_s;
        sound_rst  <= rst_s || (res_s != res_prev);
        load_pair  <= 1'b0;
        scale_v1   <= 1'b0;
        scale_v2   <= 1'b0;
        scale_v3   <= 1'b0;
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

        // Keep gain/ramp_div outside pause/rate conditions for clean CE fanout at 200+ MHz.
        if (rst_s) begin
            gain     <= 5'd16;
            ramp_div <= 4'd0;
        end else if (load_pair) begin
            if (ramp_div == 4'd15) begin
                ramp_div <= 4'd0;
                if (mute && gain != 5'd0)       gain <= gain - 5'd1;
                else if (!mute && gain < 5'd16) gain <= gain + 5'd1;
            end else
                ramp_div <= ramp_div + 4'd1;
        end

        if (sound_rst) begin
            cts           <= cts_for_res(res_s);
            samples       <= 6'd0;
            samp_clks     <= 13'd0;
            rate_streak   <= 3'd0;
            samp_seen     <= 1'b0;
            rate_det_32k  <= 1'b0;
            clocks_lo     <= 12'd0;
            clocks_hi     <= 8'd0;
            clocks_c      <= 1'b0;
            discard_first <= 1'b1;
            pause_cnt     <= 15'd0;
            aud_active    <= 1'b0;
            if (rst_s_d) aud_32k <= 1'b0;
        end else begin
            rate_det_32k <= samp_clks >= rate_thresh;
            if (tick) begin
                pause_cnt <= 15'd0;
                if (!side_before && sd[1]) load_pair <= 1'b1;
            end else if (pause_cnt != 15'd16384) begin
                pause_cnt <= pause_cnt + 15'd1;
            end else begin
                // >92-110 us without bit_clock (loading screen): prevent 20-bit CTS wrap.
                aud_active    <= 1'b0;
                samples       <= 6'd0;
                samp_clks     <= 13'd0;
                rate_streak   <= 3'd0;
                samp_seen     <= 1'b0;
                rate_det_32k  <= 1'b0;
                clocks_lo     <= 12'd0;
                clocks_hi     <= 8'd0;
                clocks_c      <= 1'b0;
                discard_first <= 1'b1;
            end

            // Stage 1: partial shift-add terms + registered 32 kHz / 48 kHz detector
            if (load_pair) begin
                aud_active <= 1'b1;
                samp_seen  <= 1'b1;
                samp_clks  <= {12'd0, inc};
                if (samp_seen) begin
                    if (rate_det_32k != aud_32k) begin
                        if (&rate_streak) begin
                            aud_32k       <= rate_det_32k;
                            rate_streak   <= 3'd0;
                            samples       <= 6'd0;
                            clocks_lo     <= 12'd0;
                            clocks_hi     <= 8'd0;
                            clocks_c      <= 1'b0;
                            discard_first <= 1'b1;
                            cts           <= cts_for_res(res_s);
                        end else
                            rate_streak <= rate_streak + 3'd1;
                    end else
                        rate_streak <= 3'd0;
                end
                l_raw1   <= $signed(left_tmp);
                r_raw1   <= $signed(right_tmp);
                g_unity1 <= gain[4];
                l_p0     <= gain[0] ? $signed(left_tmp)         : 16'sd0;
                l_p1     <= gain[1] ? $signed({left_tmp, 1'b0}) : 17'sd0;
                l_p2     <= gain[2] ? $signed({left_tmp, 2'b0}) : 18'sd0;
                l_p3     <= gain[3] ? $signed({left_tmp, 3'b0}) : 19'sd0;
                r_p0     <= gain[0] ? $signed(right_tmp)         : 16'sd0;
                r_p1     <= gain[1] ? $signed({right_tmp, 1'b0}) : 17'sd0;
                r_p2     <= gain[2] ? $signed({right_tmp, 2'b0}) : 18'sd0;
                r_p3     <= gain[3] ? $signed({right_tmp, 3'b0}) : 19'sd0;
                scale_v1 <= 1'b1;
            end else if (!(&samp_clks))
                samp_clks <= samp_clks + {12'd0, inc};
            // Stage 2: pure 2-input partial sums (zero muxes before carry chains)
            if (scale_v1) begin
                l_raw2   <= l_raw1;
                r_raw2   <= r_raw1;
                g_unity2 <= g_unity1;
                l_lo     <= {{5{l_p0[15]}}, l_p0} + {{4{l_p1[16]}}, l_p1};
                l_hi     <= {{3{l_p2[17]}}, l_p2} + {{2{l_p3[18]}}, l_p3};
                r_lo     <= {{5{r_p0[15]}}, r_p0} + {{4{r_p1[16]}}, r_p1};
                r_hi     <= {{3{r_p2[17]}}, r_p2} + {{2{r_p3[18]}}, r_p3};
                scale_v2 <= 1'b1;
            end
            // Stage 3: combine partial sums
            if (scale_v2) begin
                l_raw    <= l_raw2;
                r_raw    <= r_raw2;
                g_unity  <= g_unity2;
                l_acc    <= l_lo + l_hi;
                r_acc    <= r_lo + r_hi;
                scale_v3 <= 1'b1;
            end
            // Stage 4: rounding + unity bypass (bit-exact raw sample when gain == 16)
            if (scale_v3) begin
                left       <= g_unity ? l_raw : l_rnd[19:4];
                right      <= g_unity ? r_raw : r_rnd[19:4];
                strobe     <= 1'b1;
                pair_pulse <= 1'b1;
            end

            other     <= !other;
            clocks_lo <= clocks_lo + {11'd0, inc};
            clocks_c  <= inc && (&clocks_lo);
            clocks_hi <= clocks_hi + {7'd0, clocks_c};

            if (pair_pulse) begin
                samples <= samples == acr_wrap ? 6'd0 : samples + 6'd1;
                if (samples == acr_wrap) begin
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
