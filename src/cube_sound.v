// SPDX-FileCopyrightText: 2026 SpiLiam
// SPDX-License-Identifier: CERN-OHL-S-2.0
// Source: https://github.com/SpiLiam/OpenCubeHDMI
// The console's sound: three wires, 16 bits a side, highest bit first. A side is complete at the first bit clock after
// `side` has changed; `side` is 1 during the left one. Measures how many of our clocks 48 (or 32) samples take (CTS),
// with resolution-matched preload, a loading-screen bit_clock pause watchdog, first-window discard, a 0-DSP pop-free
// linear soft-mute ramp, channel routing (STEREO/SWAP/MONO/MUTE), time-multiplexed digital gain (-12..+12 dB, bit-exact
// bypass at 0 dB) with soft-clipper (knee +-24576), and a leaky peak VU/clip meter.
module cube_sound (
    input  wire        clk,
    input  wire        reset,
    input  wire [1:0]  res_in,
    input  wire        half,            // see hdmi_tx: only every other clock counts
    input  wire        mute,            // 1: smoothly ramp down to 0
    input  wire        i2s_delay,       // 0: 0-BCLK left-justified (GC DOL-001), 1: 1-BCLK Philips I2S
    input  wire [2:0]  aud_gain,        // 0: 0dB (bypass), 1:+3, 2:+6, 3:+9, 4:+12, 5:-3, 6:-6, 7:-12 dB
    input  wire [1:0]  aud_route,       // 0: STEREO, 1: SWAP, 2: MONO, 3: MUTE
    input  wire        bit_clock, side, bit_in,
    output reg         strobe,
    output reg  [15:0] left, right,
    output reg  [19:0] cts,
    output reg         aud_active,
    output reg         aud_32k,         // 1 when 32 kHz audio detected (N=4096, 32-sample ACR window)
    output reg         aud_flush,       // 1-clk pulse on pause or 32<->48 kHz rate switch
    output reg  [2:0]  vu_l, vu_r,      // 0..7 leaky peak meter
    output reg         vu_clip,         // sticky soft-clip indicator
    output reg         vu_tog           // toggles on peak rise or every 1024-sample decay window
);
    function [19:0] cts_for_res(input [1:0] r);
        case (r)
            2'd0:    cts_for_res = 20'd74176;
            2'd2:    cts_for_res = 20'd178022;
            default: cts_for_res = 20'd148352;
        endcase
    endfunction

    function signed [11:0] gain_mult(input [2:0] g);
        case (g)
            3'd1:    gain_mult = 12'sd362;  // +3 dB
            3'd2:    gain_mult = 12'sd512;  // +6 dB
            3'd3:    gain_mult = 12'sd724;  // +9 dB
            3'd4:    gain_mult = 12'sd1019; // +12 dB
            3'd5:    gain_mult = 12'sd181;  // -3 dB
            3'd6:    gain_mult = 12'sd128;  // -6 dB
            3'd7:    gain_mult = 12'sd64;   // -12 dB
            default: gain_mult = 12'sd256;  //  0 dB
        endcase
    endfunction

    function [2:0] abs_to_vu(input [14:0] a);
        if (a < 15'd128)        abs_to_vu = 3'd0;
        else if (a < 15'd512)   abs_to_vu = 3'd1;
        else if (a < 15'd1536)  abs_to_vu = 3'd2;
        else if (a < 15'd4096)  abs_to_vu = 3'd3;
        else if (a < 15'd8192)  abs_to_vu = 3'd4;
        else if (a < 15'd16384) abs_to_vu = 3'd5;
        else if (a < 15'd26000) abs_to_vu = 3'd6;
        else                    abs_to_vu = 3'd7;
    endfunction

    function [16:0] soft_clip(input signed [18:0] x);
        reg signed [18:0] sc;
        reg               cl;
        begin
            if (x > 19'sd24576) begin
                sc = 19'sd24576 + ((x - 19'sd24576) >>> 2);
                if (sc > 19'sd32767) sc = 19'sd32767;
                cl = 1'b1;
            end else if (x < -19'sd24576) begin
                sc = -19'sd24576 - ((-19'sd24576 - x) >>> 2);
                if (sc < -19'sd32768) sc = -19'sd32768;
                cl = 1'b1;
            end else begin
                sc = x;
                cl = 1'b0;
            end
            soft_clip = {cl, sc[15:0]};
        end
    endfunction

    initial begin
        cts = 20'd148352; aud_active = 1'b0; aud_32k = 1'b0; aud_flush = 1'b0;
        vu_l = 3'd0; vu_r = 3'd0; vu_clip = 1'b0; vu_tog = 1'b0;
    end
    reg [2:0]  bc;
    reg [1:0]  sd, bi, res_s, res_prev, route_s;
    reg [2:0]  gain_s;
    reg        rst_s /* synthesis syn_preserve = 1 */;
    reg        rst_s_d;
    reg        sound_rst /* synthesis syn_preserve = 1 */;
    reg        side_before;
    reg [15:0] shift, left_held, left_tmp, right_tmp;
    reg        load_pair, scale_v0, scale_v1, scale_v2, scale_v3, scale_v4, scale_v5, scale_v6, scale_v7, scale_v8, scale_v9;
    reg        pair_pulse, strobe_vu, strobe_vu2;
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
    reg signed [15:0] l_rt_r, r_rt_r;
    reg signed [16:0] l_p0, r_p0;
    reg signed [16:0] l_p1, r_p1;
    reg signed [17:0] l_p2, r_p2;
    reg signed [18:0] l_p3, r_p3;
    reg signed [20:0] l_lo, l_hi, r_lo, r_hi;
    reg signed [20:0] l_acc, r_acc;
    reg signed [15:0] l_ramp, r_ramp;
    reg signed [11:0] g_mul_r;
    reg               g_bypass_r;
    reg signed [15:0] mul_a;
    reg signed [11:0] mul_b;
    reg signed [27:0] mul_p;
    reg signed [18:0] l_scaled, r_scaled;
    reg               l_gt_k, l_lt_k, r_gt_k, r_lt_k;
    reg signed [18:0] l_dpos, l_dneg, l_sc_d, r_dpos, r_dneg, r_sc_d;
    reg signed [18:0] sc_delta_l, sc_delta_r, sc_base_l, sc_base_r;
    reg signed [18:0] sc_sum_l, sc_sum_r;
    reg               sc_cl_l, sc_cl_r, sc_cl_l_d, sc_cl_r_d;
    reg [16:0]        l_sc_r, r_sc_r;
    reg               scale_v7a, scale_v8a, scale_v9a;
    reg [2:0]         inst_vu_l_r, inst_vu_r_r;
    reg               clip_hit_r;
    reg [9:0]         vu_win_cnt;
    reg               vu_win_end;       // vu_win_cnt is all ones (registered; strobes are many clocks apart)
    reg               vu_clip_win;
    reg        other /* synthesis syn_preserve = 1 */ = 1'b0;
    reg        half_s /* synthesis syn_preserve = 1 */ = 1'b0;
    wire       tick = bc[1] && !bc[2];
    wire       inc  = !half_s || other;
    wire       eff_mute = mute || (route_s == 2'd3);
    wire [15:0] latched_word = i2s_delay ? {shift[14:0], bi[1]} : shift;
    wire [12:0] rate_thresh = (res_s == 2'd0) ? 13'd1920 : (res_s == 2'd2) ? 13'd4608 : 13'd3840;
    wire [5:0]  acr_wrap    = aud_32k ? 6'd31 : 6'd47;
    wire signed [16:0] mono_sum = $signed({left_tmp[15], left_tmp}) + $signed({right_tmp[15], right_tmp});
    wire signed [15:0] l_rt_w = (route_s == 2'd1) ? $signed(right_tmp) : (route_s == 2'd2) ? mono_sum[16:1] : $signed(left_tmp);
    wire signed [15:0] r_rt_w = (route_s == 2'd1) ? $signed(left_tmp)  : (route_s == 2'd2) ? mono_sum[16:1] : $signed(right_tmp);
    wire signed [27:0] mul_rnd = mul_p + 28'sd128;
    // Soft-clip clamp stage (pure 1-level clamp after registered 2-input add sc_sum_l/r)
    function [16:0] soft_clip_clamp(input cl, input signed [18:0] sc);
        reg signed [18:0] out_v;
        begin
            out_v = sc;
            if (cl) begin
                if (sc > 19'sd32767)       out_v = 19'sd32767;
                else if (sc < -19'sd32768) out_v = -19'sd32768;
            end
            soft_clip_clamp = {cl, out_v[15:0]};
        end
    endfunction
    wire [14:0] abs_l = left[15]  ? ~left[14:0]  : left[14:0];
    wire [14:0] abs_r = right[15] ? ~right[14:0] : right[14:0];
    wire [2:0]  inst_vu_l = abs_to_vu(abs_l);
    wire [2:0]  inst_vu_r = abs_to_vu(abs_r);

    always @(posedge clk) begin
        half_s  <= half;
        rst_s   <= reset;
        res_s   <= res_in;
        gain_s  <= aud_gain;
        route_s <= aud_route;
        bc <= {bc[1:0], bit_clock}; sd <= {sd[0], side}; bi <= {bi[0], bit_in};
        res_prev   <= res_s;
        rst_s_d    <= rst_s;
        sound_rst  <= rst_s || (res_s != res_prev);
        load_pair  <= 1'b0;
        scale_v0   <= 1'b0;
        scale_v1   <= 1'b0;
        scale_v2   <= 1'b0;
        scale_v3   <= 1'b0;
        scale_v4   <= 1'b0;
        scale_v5   <= 1'b0;
        scale_v6   <= 1'b0;
        scale_v7   <= 1'b0;
        scale_v7a  <= 1'b0;
        scale_v8   <= 1'b0;
        scale_v8a  <= 1'b0;
        scale_v9   <= 1'b0;
        scale_v9a  <= 1'b0;
        pair_pulse <= 1'b0;
        strobe     <= 1'b0;
        strobe_vu  <= 1'b0;
        strobe_vu2 <= 1'b0;
        aud_flush  <= 1'b0;

        // Keep I2S data shift/latch registers outside rst_s/res_s to eliminate CE fanout paths.
        if (tick) begin
            shift       <= {shift[14:0], bi[1]};
            side_before <= sd[1];
            if (side_before && !sd[1]) left_held <= latched_word;
            if (!side_before && sd[1]) begin
                left_tmp  <= left_held;
                right_tmp <= latched_word;
            end
        end

        // Keep gain/ramp_div outside pause/rate conditions for clean CE fanout at 200+ MHz.
        if (rst_s) begin
            gain     <= 5'd16;
            ramp_div <= 4'd0;
        end else if (load_pair) begin
            if (ramp_div == 4'd15) begin
                ramp_div <= 4'd0;
                if (eff_mute && gain != 5'd0)       gain <= gain - 5'd1;
                else if (!eff_mute && gain < 5'd16) gain <= gain + 5'd1;
            end else
                ramp_div <= ramp_div + 4'd1;
        end

        // Keep inst_vu_l_r/inst_vu_r_r outside sound_rst so sound_rst doesn't hit their RESET pins.
        if (strobe_vu) begin
            inst_vu_l_r <= inst_vu_l;
            inst_vu_r_r <= inst_vu_r;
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
            vu_l          <= 3'd0;
            vu_r          <= 3'd0;
            vu_clip       <= 1'b0;
            vu_win_cnt    <= 10'd0;
            vu_clip_win   <= 1'b0;
            clip_hit_r    <= 1'b0;
            if (rst_s_d) begin
                aud_32k <= 1'b0;
                vu_tog  <= 1'b0;
            end
        end else begin
            rate_det_32k <= samp_clks >= rate_thresh;
            if (tick) begin
                pause_cnt <= 15'd0;
                if (!side_before && sd[1]) load_pair <= 1'b1;
            end else if (!pause_cnt[14]) begin
                pause_cnt <= pause_cnt + 15'd1;
            end else begin
                // >92-110 us without bit_clock (loading screen): prevent 20-bit CTS wrap.
                if (aud_active) aud_flush <= 1'b1;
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
                vu_l          <= 3'd0;
                vu_r          <= 3'd0;
                vu_clip       <= 1'b0;
            end

            // Stage 1: routing + partial shift-add ramp terms + registered 32 kHz / 48 kHz detector
            if (load_pair) begin
                aud_active <= 1'b1;
                samp_seen  <= 1'b1;
                samp_clks  <= {12'd0, inc};
                if (samp_seen) begin
                    if (rate_det_32k != aud_32k) begin
                        if (&rate_streak) begin
                            aud_32k       <= rate_det_32k;
                            aud_flush     <= 1'b1;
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
                l_rt_r   <= l_rt_w;
                r_rt_r   <= r_rt_w;
                scale_v0 <= 1'b1;
            end else if (!(&samp_clks))
                samp_clks <= samp_clks + {12'd0, inc};

            vu_win_end <= &vu_win_cnt;
            // Leaky peak VU meter (2-stage pipeline: abs_to_vu -> compare/decay/toggle)
            if (strobe_vu) begin
                strobe_vu2  <= 1'b1;
            end
            if (strobe_vu2) begin
                if (clip_hit_r) begin
                    vu_clip     <= 1'b1;
                    vu_clip_win <= 1'b1;
                end
                if (vu_win_end) begin
                    vu_win_cnt  <= 10'd0;
                    vu_clip_win <= 1'b0;
                    if (!clip_hit_r && !vu_clip_win) vu_clip <= 1'b0;
                    vu_l <= (inst_vu_l_r >= vu_l) ? inst_vu_l_r : (vu_l - 3'd1);
                    vu_r <= (inst_vu_r_r >= vu_r) ? inst_vu_r_r : (vu_r - 3'd1);
                    vu_tog <= !vu_tog;
                end else begin
                    vu_win_cnt <= vu_win_cnt + 10'd1;
                    if (inst_vu_l_r > vu_l) begin vu_l <= inst_vu_l_r; vu_tog <= !vu_tog; end
                    if (inst_vu_r_r > vu_r) begin vu_r <= inst_vu_r_r; vu_tog <= !vu_tog; end
                end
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

        // Audio gain & soft-clip pipeline kept outside sound_rst (valid flags are cleared every cycle/rst!)
        // Stage 1b: partial shift-add ramp terms from registered l_rt_r/r_rt_r (+8 folded into p0)
        // (loaded on every clock: the next stage only reads them one clock after scale_v0)
        begin
            l_p0     <= (gain[0] ? $signed({l_rt_r[15], l_rt_r}) : 17'sd0) + 17'sd8;
            l_p1     <= gain[1] ? {l_rt_r, 1'b0}          : 17'sd0;
            l_p2     <= gain[2] ? {l_rt_r, 2'b0}          : 18'sd0;
            l_p3     <= gain[3] ? {l_rt_r, 3'b0}          : 19'sd0;
            r_p0     <= (gain[0] ? $signed({r_rt_r[15], r_rt_r}) : 17'sd0) + 17'sd8;
            r_p1     <= gain[1] ? {r_rt_r, 1'b0}          : 17'sd0;
            r_p2     <= gain[2] ? {r_rt_r, 2'b0}          : 18'sd0;
            r_p3     <= gain[3] ? {r_rt_r, 3'b0}          : 19'sd0;
            scale_v1 <= scale_v0;
        end
        // Stage 2: pure 2-input partial sums (+8 already in l_p0/r_p0)
        if (scale_v1) begin
            l_lo     <= {{4{l_p0[16]}}, l_p0} + {{4{l_p1[16]}}, l_p1};
            l_hi     <= {{3{l_p2[17]}}, l_p2} + {{2{l_p3[18]}}, l_p3};
            r_lo     <= {{4{r_p0[16]}}, r_p0} + {{4{r_p1[16]}}, r_p1};
            r_hi     <= {{3{r_p2[17]}}, r_p2} + {{2{r_p3[18]}}, r_p3};
            scale_v2 <= 1'b1;
        end
        // Stage 3: combine partial sums
        if (scale_v2) begin
            l_acc    <= l_lo + l_hi;
            r_acc    <= r_lo + r_hi;
            scale_v3 <= 1'b1;
        end
        // Stage 4: ramp rounding + unity ramp bypass; latch gain settings
        if (scale_v3) begin
            l_ramp     <= gain[4] ? l_rt_r : l_acc[19:4];
            r_ramp     <= gain[4] ? r_rt_r : r_acc[19:4];
            g_mul_r    <= gain_mult(gain_s);
            g_bypass_r <= (gain_s == 3'd0);
            scale_v4   <= 1'b1;
        end
        // Stage 5: single time-multiplexed DSP multiply — feed L
        if (scale_v4) begin
            mul_a    <= l_ramp;
            mul_b    <= g_mul_r;
            scale_v5 <= 1'b1;
        end
        // Stage 6: DSP product for L; feed R
        if (scale_v5) begin
            mul_p    <= mul_a * mul_b;
            mul_a    <= r_ramp;
            scale_v6 <= 1'b1;
        end
        // Stage 7: capture L rounded; DSP product for R
        if (scale_v6) begin
            l_scaled <= mul_rnd[26:8];
            mul_p    <= mul_a * mul_b;
            scale_v7 <= 1'b1;
        end
        // Stage 7a: soft-clip L stage 1a (sub/cmp); capture R rounded
        // Bit-exact: for x < -24576, floor((x + 24576 + 3)/4) == -floor((-24576 - x)/4) (no 19-bit neg!)
        if (scale_v7) begin
            l_gt_k    <= (l_scaled > 19'sd24576);
            l_lt_k    <= (l_scaled < -19'sd24576);
            l_dpos    <= l_scaled - 19'sd24576;
            l_dneg    <= l_scaled + 19'sd24579;
            l_sc_d    <= l_scaled;
            r_scaled  <= mul_rnd[26:8];
            scale_v7a <= 1'b1;
        end
        // Stage 8: soft-clip L stage 1b (mux); soft-clip R stage 1a (sub/cmp)
        if (scale_v7a) begin
            sc_cl_l    <= l_gt_k || l_lt_k;
            sc_base_l  <= l_gt_k ? 19'sd24576 : l_lt_k ? -19'sd24576 : l_sc_d;
            sc_delta_l <= l_gt_k ? (l_dpos >>> 2) : l_lt_k ? (l_dneg >>> 2) : 19'sd0;
            r_gt_k     <= (r_scaled > 19'sd24576);
            r_lt_k     <= (r_scaled < -19'sd24576);
            r_dpos     <= r_scaled - 19'sd24576;
            r_dneg     <= r_scaled + 19'sd24579;
            r_sc_d     <= r_scaled;
            scale_v8   <= 1'b1;
        end
        // Stage 8a: soft-clip L pure add; soft-clip R stage 1b (mux)
        if (scale_v8) begin
            sc_sum_l   <= sc_base_l + sc_delta_l;
            sc_cl_l_d  <= sc_cl_l;
            sc_cl_r    <= r_gt_k || r_lt_k;
            sc_base_r  <= r_gt_k ? 19'sd24576 : r_lt_k ? -19'sd24576 : r_sc_d;
            sc_delta_r <= r_gt_k ? (r_dpos >>> 2) : r_lt_k ? (r_dneg >>> 2) : 19'sd0;
            scale_v8a  <= 1'b1;
        end
        // Stage 9a: soft-clip L pure clamp; soft-clip R pure add
        if (scale_v8a) begin
            l_sc_r    <= soft_clip_clamp(sc_cl_l_d, sc_sum_l);
            sc_sum_r  <= sc_base_r + sc_delta_r;
            sc_cl_r_d <= sc_cl_r;
            scale_v9a <= 1'b1;
        end
        // Stage 9b: soft-clip R pure clamp
        if (scale_v9a) begin
            r_sc_r   <= soft_clip_clamp(sc_cl_r_d, sc_sum_r);
            scale_v9 <= 1'b1;
        end
        // Stage 10: output final stereo pair (bit-exact bypass at 0 dB)
        if (scale_v9 && !sound_rst) begin
            left       <= g_bypass_r ? l_ramp : l_sc_r[15:0];
            right      <= g_bypass_r ? r_ramp : r_sc_r[15:0];
            clip_hit_r <= !g_bypass_r && (l_sc_r[16] || r_sc_r[16]);
            strobe     <= 1'b1;
            strobe_vu  <= 1'b1;
            pair_pulse <= 1'b1;
        end
    end
endmodule
