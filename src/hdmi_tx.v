// SPDX-FileCopyrightText: 2026 SpiLiam
// SPDX-License-Identifier: CERN-OHL-S-2.0
// Source: https://github.com/SpiLiam/OpenCubeHDMI
// HDMI transmitter with stereo sound, in small pipelined steps so that it holds 178 MHz in a Gowin GW5A.
//
// The picture source sees (x, y) and must answer with rgb PICTURE_DELAY clocks later. Every line carries one packet in its
// blanking: two sound samples when there are two, else clock, picture or sound information, else nothing.
//
// With `half`, a point lasts two clocks and each bit is sent twice. Most registers then simply hold each value for two
// clocks. Those that count or accumulate move once a point: `even` is 1 in the last clock of the values that come an even
// number of clocks after x, `odd` in that of the others. Without `half`, both are always 1.
module hdmi_tx #(
    parameter PICTURE_DELAY = 4,
    // 128 x fs = point rate x N / cts
    parameter [19:0] N = 20'd6144
) (
    input  wire        clk,
    input  wire        reset,
    input  wire        half,
    input  wire [11:0] h_active, h_total, h_sync, h_sync_end,           // see formats
    input  wire [10:0] v_active, v_total, v_sync, v_sync_end,
    input  wire [4:0]  extra,          // so many lines of blanking last `stretch` points more, to keep in step with a source
    input  wire [1:0]  stretch,
    input  wire [7:0]  shape, code,
    input  wire        restart,        // jump to the start of the last line of blanking
    input  wire        sound_on,       // 0: plain DVI, for finding out what a screen refuses
    input  wire        tv_range,       // 0: Full 0-255, 1: TV Limited 16-235 (AVI Q field)
    input  wire        aud_32k,        // 0: 48 kHz (N=6144), 1: 32 kHz (N=4096, IEC bits 24+25)
    input  wire        allm,           // 1: send HDMI 2.1 HF-VSIF ALLM (0x81) every frame
    input  wire        avmute,         // 1: send HDMI GCP (0x03) SET_AVMUTE; 2-frame CLEAR_AVMUTE on fall
    input  wire        aud_flush,      // 1-clk pulse: reset audio pairing & IEC frame counter
    input  wire        v_neg,          // 1: active-low VSync (CVT-RB +H/-V for 1920x1440)
    output reg  [11:0] x,
    output reg  [10:0] y,
    output reg  [11:0] x_ext /* synthesis syn_preserve = 1 */,
    output reg  [10:0] y_ext /* synthesis syn_preserve = 1 */,
    output reg         even, odd,
    input  wire [23:0] rgb,
    input  wire [19:0] cts,
    input  wire        sample_strobe,  // one clock per sound sample
    input  wire [15:0] left,
    input  wire [15:0] right,
    output reg  [9:0]  tmds0,          // blue, green, red, clock; bit 0 leaves first
    output reg  [9:0]  tmds1,
    output reg  [9:0]  tmds2,
    output reg  [9:0]  tmds_clock
);
    // after the picture: preamble 8, guard 2, packet of 32, guard 2
    localparam I_PREAMBLE = 4, I_GUARD = 12, I_DATA = 14, I_GUARD2 = 46, I_END = 48;

    // ------------------------------------------------------------ position
    // Local registered copies of formats bounds decouple cross-module routing.
    reg [11:0] h_act_t  /* synthesis syn_preserve = 1 */;
    reg [11:0] h_tot_t  /* synthesis syn_preserve = 1 */;
    reg [11:0] h_syn_t  /* synthesis syn_preserve = 1 */;
    reg [11:0] h_syne_t /* synthesis syn_preserve = 1 */;
    reg [10:0] v_act_t  /* synthesis syn_preserve = 1 */;
    reg [10:0] v_tot_t  /* synthesis syn_preserve = 1 */;
    reg [10:0] v_syn_t  /* synthesis syn_preserve = 1 */;
    reg [10:0] v_syne_t /* synthesis syn_preserve = 1 */;
    reg [4:0]  extra_t   /* synthesis syn_preserve = 1 */;
    reg [1:0]  stretch_t /* synthesis syn_preserve = 1 */;
    reg [7:0]  shape_t   /* synthesis syn_preserve = 1 */;
    reg [7:0]  code_t    /* synthesis syn_preserve = 1 */;
    reg        tv_range_t /* synthesis syn_preserve = 1 */;
    reg        aud_32k_t  /* synthesis syn_preserve = 1 */;
    reg        allm_t     /* synthesis syn_preserve = 1 */;
    reg        avmute_t   /* synthesis syn_preserve = 1 */;
    reg        v_neg_t    /* synthesis syn_preserve = 1 */;
    // Local registered restart/reset cuts cross-module fanout into x_ext/aud_fifo CE/RESET.
    reg        restart_r /* synthesis syn_preserve = 1 */;
    reg        rst_aud   /* synthesis syn_preserve = 1 */;
    // Defer restart if currently inside a Data Island or video guard/preamble so packets/guards never tear.
    reg        restart_pend;
    reg [6:0]  restart_delay;
    reg        do_restart_r   /* synthesis syn_preserve = 1 */ = 1'b0;
    reg        do_restart_ext /* synthesis syn_preserve = 1 */ = 1'b0;
    wire       in_island_zone = island_pre || island_guard || island;
    wire       restart_fire   = (restart_r || restart_pend) && !in_island_zone && !video_pre && !video_guard && !do_restart_r;
    // Local registered reset/restart decouples global reset from stage 2, island & x/y regs.
    reg        rst_tx   /* synthesis syn_preserve = 1 */;
    reg        rst_tx_i /* synthesis syn_preserve = 1 */;
    reg        rst_pos  /* synthesis syn_preserve = 1 */;
    reg        rst_ext  /* synthesis syn_preserve = 1 */;
    // Dedicated preserved copies of even/odd keep fanout low and prevent cross-module register merging.
    reg        last_x, last_y, longer, longer_ge, longer_lt;
    reg        last_x_cmp /* synthesis syn_preserve = 1 */;
    reg        last_x_pkt /* synthesis syn_preserve = 1 */;
    reg        last_x_ext /* synthesis syn_preserve = 1 */;
    reg        last_y_ext /* synthesis syn_preserve = 1 */;
    reg [10:0] next_y, next_y_ext;
    reg [10:0] y_cmp /* synthesis syn_preserve = 1 */;
    reg [10:0] y_pkt /* synthesis syn_preserve = 1 */;
    reg [11:0] h_end, h_short, h_long;
    reg [11:0] h_end_ext /* synthesis syn_preserve = 1 */;
    reg [10:0] v_last, long_start, long_end;
    reg [10:0] v_last_ext /* synthesis syn_preserve = 1 */;
    reg        half_pos /* synthesis syn_preserve = 1 */;
    reg        half_out /* synthesis syn_preserve = 1 */;
    reg        even_pos  /* synthesis syn_preserve = 1 */ = 1'b0;
    reg        even_pkt  /* synthesis syn_preserve = 1 */ = 1'b0;
    reg        odd_pkt   /* synthesis syn_preserve = 1 */ = 1'b1;
    reg        even_out  /* synthesis syn_preserve = 1 */ = 1'b0;
    reg        odd_out   /* synthesis syn_preserve = 1 */ = 1'b1;
    reg        even_l0   /* synthesis syn_preserve = 1 */ = 1'b0;
    reg        odd_l0    /* synthesis syn_preserve = 1 */ = 1'b1;
    reg        even_l1   /* synthesis syn_preserve = 1 */ = 1'b0;
    reg        odd_l1    /* synthesis syn_preserve = 1 */ = 1'b1;
    reg        even_l2   /* synthesis syn_preserve = 1 */ = 1'b0;
    reg        odd_l2    /* synthesis syn_preserve = 1 */ = 1'b1;
    reg        even_ext  /* synthesis syn_preserve = 1 */ = 1'b0;
    reg        odd_ext   /* synthesis syn_preserve = 1 */ = 1'b1;
    initial begin even = 0; odd = 1; end
    // x == h_end in two levels of LUTs (two bits of each side per LUT, then their AND) instead of a carry chain.
    wire [5:0] x_same    /* synthesis syn_keep = 1 */;
    wire [5:0] x_ext_same /* synthesis syn_keep = 1 */;
    genvar b;
    generate for (b = 0; b < 6; b = b + 1) begin : same
        assign x_same[b]     = x[2*b+1:2*b]     == h_end[2*b+1:2*b];
        assign x_ext_same[b] = x_ext[2*b+1:2*b] == h_end_ext[2*b+1:2*b];
    end endgenerate
    always @(posedge clk) begin
        h_act_t    <= h_active;
        h_tot_t    <= h_total;
        h_syn_t    <= h_sync;
        h_syne_t   <= h_sync_end;
        v_act_t    <= v_active;
        v_tot_t    <= v_total;
        v_syn_t    <= v_sync;
        v_syne_t   <= v_sync_end;
        extra_t    <= extra;
        stretch_t  <= stretch;
        shape_t    <= shape;
        code_t     <= code;
        tv_range_t <= tv_range;
        aud_32k_t  <= aud_32k;
        allm_t     <= allm;
        avmute_t   <= avmute;
        v_neg_t    <= v_neg;
        restart_r  <= restart;
        rst_aud    <= reset;
        do_restart_r   <= restart_fire;
        do_restart_ext <= restart_fire;
        if (reset) begin
            restart_pend   <= 1'b0;
            restart_delay  <= 7'd0;
            do_restart_r   <= 1'b0;
            do_restart_ext <= 1'b0;
        end else if (do_restart_r) begin
            restart_delay <= 7'd0;
        end else if (restart_fire) begin
            restart_pend  <= 1'b0;
        end else if (restart_r || restart_pend) begin
            restart_pend  <= 1'b1;
            if (even_pos && !(&restart_delay)) restart_delay <= restart_delay + 7'd1;
        end
        rst_tx     <= reset || restart_fire || do_restart_r;
        rst_tx_i   <= reset || restart_fire || do_restart_r;
        rst_pos    <= reset;
        rst_ext    <= reset;
        half_pos   <= half;
        half_out   <= half;
        even       <= !half || !even;
        odd        <= !half || even;
        even_pos   <= !half || !even_pos;
        even_pkt   <= !half || !even_pkt;
        odd_pkt    <= !half || even_pkt;
        even_out   <= !half || !even_out;
        odd_out    <= !half || even_out;
        even_l0    <= !half || !even_l0;
        odd_l0     <= !half || even_l0;
        even_l1    <= !half || !even_l1;
        odd_l1     <= !half || even_l1;
        even_l2    <= !half || !even_l2;
        odd_l2     <= !half || even_l2;
        even_ext   <= !half || !even_ext;
        odd_ext    <= !half || even_ext;
        h_short    <= h_tot_t - (half_pos ? 12'd1 : 12'd2);
        h_long     <= h_short + {10'd0, stretch_t};
        long_start <= v_act_t + 11'd10;
        long_end   <= long_start + {6'd0, extra_t};
        v_last     <= v_tot_t - 11'd1;
        v_last_ext <= v_tot_t - 11'd1;
        longer_ge  <= y_cmp >= long_start;
        longer_lt  <= y_cmp < long_end;
        longer     <= longer_ge && longer_lt;
        h_end      <= longer ? h_long : h_short;
        h_end_ext  <= longer ? h_long : h_short;
        last_x     <= &x_same;
        last_x_cmp <= &x_same;
        last_x_pkt <= &x_same;
        last_y     <= y == v_last;
        last_x_ext <= &x_ext_same;
        last_y_ext <= y_ext == v_last_ext;
        // Precompute next_y unconditionally (y changes only once per line) to drop the 11-bit adder from y's critical path.
        next_y     <= last_y ? 11'd0 : y + 11'd1;
        next_y_ext <= last_y_ext ? 11'd0 : y_ext + 11'd1;
        if (rst_pos) begin
            x <= 12'd0; y <= 11'd0; y_cmp <= 11'd0; y_pkt <= 11'd0;
        end else if (do_restart_r) begin
            x <= {5'd0, restart_delay}; y <= v_last; y_cmp <= v_last; y_pkt <= v_last;
            last_x <= 1'b0; last_x_cmp <= 1'b0; last_x_pkt <= 1'b0;
        end else if (even_pos) begin
            if (last_x) begin
                x <= 12'd0;
                y <= next_y;
            end else
                x <= x + 12'd1;
            if (last_x_cmp) y_cmp <= next_y;
            if (last_x_pkt) y_pkt <= next_y;
        end
        if (rst_ext) begin
            x_ext <= 12'd0; y_ext <= 11'd0;
        end else if (do_restart_ext) begin
            x_ext <= {5'd0, restart_delay}; y_ext <= v_last_ext;
            last_x_ext <= 1'b0;
        end else if (even_ext) begin
            if (last_x_ext) begin
                x_ext <= 12'd0;
                y_ext <= next_y_ext;
            end else
                x_ext <= x_ext + 12'd1;
        end
    end

    // ------------------------------------------------------------ stage 1: the places in the line where something changes
    localparam [11:0] I_PRE = 12'd4, I_GRD = 12'd12, I_DAT = 12'd14, I_GRD2 = 12'd46, I_END_P = 12'd48;
    reg [11:0] at_pre, at_guard, at_i_pre, at_i_guard, at_i_data, at_i_guard2, at_i_end;
    reg [10:0] v_active_m1;
    reg p_start, p_end, p_sync, p_sync_end, p_pre, p_guard, p_i_pre, p_i_guard, p_i_data, p_i_guard2, p_i_end;
    reg row_active, row_sync, next_active, prepare;
    reg row_sync_ge, row_sync_lt;
    always @(posedge clk) begin
        at_pre      <= h_tot_t - 12'd10;
        at_guard    <= h_tot_t - 12'd2;
        at_i_pre    <= h_act_t + I_PRE;
        at_i_guard  <= h_act_t + I_GRD;
        at_i_data   <= h_act_t + I_DAT;
        at_i_guard2 <= h_act_t + I_GRD2;
        at_i_end    <= h_act_t + I_END_P;
        v_active_m1 <= v_act_t - 11'd1;
        p_start     <= x == 12'd0;
        p_end       <= x == h_act_t;
        p_sync      <= x == h_syn_t;
        p_sync_end  <= x == h_syne_t;
        p_pre       <= x == at_pre;
        p_guard     <= x == at_guard;
        p_i_pre     <= x == at_i_pre;
        p_i_guard   <= x == at_i_guard;
        p_i_data    <= x == at_i_data;
        p_i_guard2  <= x == at_i_guard2;
        p_i_end     <= x == at_i_end;
        row_active  <= y_cmp < v_act_t;
        row_sync_ge <= y_cmp >= v_syn_t;
        row_sync_lt <= y_cmp < v_syne_t;
        row_sync    <= row_sync_ge && row_sync_lt;
        if (p_start || do_restart_r) next_active <= do_restart_r ? 1'b1 : last_y;
        else if (y_cmp < v_active_m1) next_active <= 1'b1;
        prepare     <= p_end && odd_pkt;    // one clock, whatever `half`
    end
    // ------------------------------------------------------------ stage 2: what each clock sends
    reg hs, vs, active, video_pre, video_guard, island_pre, island_guard, island, island_first;
    reg island_h   /* synthesis syn_preserve = 1 */;
    reg island_s0a /* synthesis syn_preserve = 1 */;
    reg island_s0b /* synthesis syn_preserve = 1 */;
    reg island_s1a /* synthesis syn_preserve = 1 */;
    reg island_s1b /* synthesis syn_preserve = 1 */;
    reg island_s2a /* synthesis syn_preserve = 1 */;
    reg island_s2b /* synthesis syn_preserve = 1 */;
    reg island_s3a /* synthesis syn_preserve = 1 */;
    reg island_s3b /* synthesis syn_preserve = 1 */;
    always @(posedge clk) begin
        if (p_sync)     begin hs <= 1'b1; vs <= row_sync; end
        if (p_sync_end) hs <= 1'b0;
        if (p_start)    begin active <= row_active; video_guard <= 1'b0; end
        if (p_end)      active <= 1'b0;
        if (p_pre)      video_pre <= next_active;
        if (p_guard)    begin video_pre <= 1'b0; video_guard <= next_active; end
        if (p_i_pre)    island_pre <= 1'b1;
        if (p_i_guard)  begin island_pre <= 1'b0; island_guard <= 1'b1; end
        if (p_i_data) begin
            island_guard <= 1'b0;
            island <= 1'b1; island_h <= 1'b1;
            island_s0a <= 1'b1; island_s0b <= 1'b1;
            island_s1a <= 1'b1; island_s1b <= 1'b1;
            island_s2a <= 1'b1; island_s2b <= 1'b1;
            island_s3a <= 1'b1; island_s3b <= 1'b1;
        end
        if (p_i_guard2) begin
            island <= 1'b0; island_h <= 1'b0;
            island_s0a <= 1'b0; island_s0b <= 1'b0;
            island_s1a <= 1'b0; island_s1b <= 1'b0;
            island_s2a <= 1'b0; island_s2b <= 1'b0;
            island_s3a <= 1'b0; island_s3b <= 1'b0;
            island_guard <= 1'b1;
        end
        if (p_i_end)    island_guard <= 1'b0;
        island_first <= p_i_data;
        if (rst_tx) begin
            {hs, vs, active, video_pre, video_guard, island_pre, island_guard} <= 7'd0;
        end
        if (rst_tx_i) begin
            {island, island_h, island_s0a, island_s0b, island_s1a, island_s1b, island_s2a, island_s2b, island_s3a, island_s3b} <= 10'd0;
        end
    end

    // ------------------------------------------------------------ 4-pair audio FIFO (8 samples = 166.7 us)
    // Absorbs 720p restart gaps and pre-settles IEC-60958 parities well before `prepare`.
    reg        strobe_r;
    reg [15:0] left_r, right_r;
    reg [15:0] l_first, r_first;
    // Split into 4x16-bit register banks with independent syn_preserve write enables (4x lower CE fanout).
    reg [15:0] aud_f0 [0:3] /* synthesis syn_ramstyle = "registers" */;
    reg [15:0] aud_f1 [0:3] /* synthesis syn_ramstyle = "registers" */;
    reg [15:0] aud_f2 [0:3] /* synthesis syn_ramstyle = "registers" */;
    reg [15:0] aud_f3 [0:3] /* synthesis syn_ramstyle = "registers" */;
    reg [15:0] fifo_w0, fifo_w1, fifo_w2, fifo_w3;
    reg        fifo_we0 /* synthesis syn_preserve = 1 */;
    reg        fifo_we1 /* synthesis syn_preserve = 1 */;
    reg        fifo_we2 /* synthesis syn_preserve = 1 */;
    reg        fifo_we3 /* synthesis syn_preserve = 1 */;
    reg [1:0]  wr_ptr, rd_ptr, head_settle;
    reg [2:0]  aud_count;
    reg [15:0] l0, r0, l1, r1;
    reg        second, pair_ready;
    wire       fifo_push = strobe_r && second;
    wire       fifo_pop  = prepare && pair_ready;
    always @(posedge clk) begin
        strobe_r <= sample_strobe;
        left_r   <= left;
        right_r  <= right;
        fifo_we0 <= fifo_push && !aud_count[2] && !rst_aud;
        fifo_we1 <= fifo_push && !aud_count[2] && !rst_aud;
        fifo_we2 <= fifo_push && !aud_count[2] && !rst_aud;
        fifo_we3 <= fifo_push && !aud_count[2] && !rst_aud;
        fifo_w0  <= l_first;
        fifo_w1  <= r_first;
        fifo_w2  <= left_r;
        fifo_w3  <= right_r;
        // Keep data registers outside rst_aud so reset never drives 64+ data-FF CE pins.
        if (strobe_r && !second) begin
            l_first <= left_r;
            r_first <= right_r;
        end
        if (fifo_we0) aud_f0[wr_ptr] <= fifo_w0;
        if (fifo_we1) aud_f1[wr_ptr] <= fifo_w1;
        if (fifo_we2) aud_f2[wr_ptr] <= fifo_w2;
        if (fifo_we3) aud_f3[wr_ptr] <= fifo_w3;
        l0 <= aud_f0[rd_ptr];
        r0 <= aud_f1[rd_ptr];
        l1 <= aud_f2[rd_ptr];
        r1 <= aud_f3[rd_ptr];
        if (rst_aud) begin
            second <= 1'b0; wr_ptr <= 2'd0; rd_ptr <= 2'd0; aud_count <= 3'd0;
            head_settle <= 2'd0; pair_ready <= 1'b0;
            fifo_we0 <= 1'b0; fifo_we1 <= 1'b0; fifo_we2 <= 1'b0; fifo_we3 <= 1'b0;
        end else begin
            if (aud_flush)
                second <= 1'b0;
            else if (strobe_r)
                second <= !second;
            if (fifo_we0) wr_ptr <= wr_ptr + 2'd1;
            if (fifo_pop) rd_ptr <= rd_ptr + 2'd1;
            case ({fifo_we0, fifo_pop})
                2'b10:   aud_count <= aud_count + 3'd1;
                2'b01:   aud_count <= aud_count - 3'd1;
                default: ;
            endcase
            if (fifo_pop || (fifo_we0 && aud_count == 3'd0))
                head_settle <= 2'd2;
            else if (head_settle != 2'd0)
                head_settle <= head_settle - 2'd1;
            pair_ready <= (aud_count != 3'd0) && (head_settle == 2'd0) && !fifo_pop;
        end
    end

    // Channel status, 192 bits: consumer, linear PCM, copy allowed, 48 kHz (bit 25) or 32 kHz (bits 24+25), 16-bit (bit 33).
    reg [6:0] frame;                    // of the pair, 96 of them
    reg       aud_32k_blk;
    reg       status0, status1, block_start, pl0, pr0, pl1, pr1;
    always @(posedge clk) begin
        if (reset || aud_flush) begin frame <= 7'd0; aud_32k_blk <= aud_32k_t; end
        else if (loaded && is_sample) begin
            if (frame == 7'd0) aud_32k_blk <= aud_32k_t;
            frame <= frame == 7'd95 ? 7'd0 : frame + 7'd1;
        end
        status0     <= (frame == 7'd1) || (aud_32k_blk && frame == 7'd12); // bit 2 (+ bit 24 for 32 kHz)
        status1     <= frame == 7'd12 || frame == 7'd16;                   // bits 25 and 33
        block_start <= frame == 7'd0;
        pl0 <= ^l0 ^ status0; pr0 <= ^r0 ^ status0;
        pl1 <= ^l1 ^ status1; pr1 <= ^r1 ^ status1;
    end

    // ------------------------------------------------------------ packets
    // What must be said waits for a line without sound. Chosen at the end of the picture line, then put into the shift
    // registers, which compute the error correction on the way out.
    localparam [7:0]  SND_SUM  = 8'h00 - (8'h84 + 8'h01 + 8'h0a + 8'h01);
    // SPD InfoFrame (0x83, 25B): Vendor="OpenCube", Product="OpenCubeHDMI    ", Source=0x08 (Game), PB0=0x97.
    localparam [55:0] SPD_SB0  = 56'h75436e65704f97;
    localparam [55:0] SPD_SB1  = 56'h436e65704f6562;
    localparam [55:0] SPD_SB2  = 56'h494d4448656275;
    localparam [55:0] SPD_SB3  = 56'h00000820202020;
    // HDMI 2.1 HF-VSIF ALLM (0x81, 5B): PB0=0x7D (ON) / 0x7F (OFF), OUI=C4-5D-D8, Ver=0x01, ALLM_Mode=1/0.
    localparam [55:0] ALLM_SB0     = 56'h000201c45dd87d;
    localparam [55:0] ALLM_SB0_OFF = 56'h000001c45dd87f;
    // HDMI 1.4b GCP (0x03): SET_AVMUTE (0x01) / CLEAR_AVMUTE (0x10).
    localparam [55:0] GCP_SET      = 56'h00000000000001;
    localparam [55:0] GCP_CLR      = 56'h00000000000010;
    reg [7:0] avi_sum;
    reg [5:0] acr_cnt;
    reg [6:0] line_no_aud;
    reg       allm_prev, avmute_prev, y_is_0, y_is_4, allm_fall, avmute_fall;
    reg [1:0] allm_clr, avmute_clr;
    reg       want_avi_hit, want_snd_hit, want_spd_hit, want_allm_hit, want_gcp_hit;
    reg       want_clock, want_avi, want_sound, want_spd, want_allm, want_gcp;
    reg       is_sample, is_clock, is_avi, is_sound, is_spd, is_allm, is_gcp, chosen, loaded, line_new;
    reg       is_gcp_s0    /* synthesis syn_preserve = 1 */;
    reg       is_gcp_s1    /* synthesis syn_preserve = 1 */;
    reg       is_gcp_s2    /* synthesis syn_preserve = 1 */;
    reg       is_gcp_s3    /* synthesis syn_preserve = 1 */;
    reg       is_clock_s0  /* synthesis syn_preserve = 1 */;
    reg       is_clock_s1  /* synthesis syn_preserve = 1 */;
    reg       is_clock_s2  /* synthesis syn_preserve = 1 */;
    reg       is_clock_s3  /* synthesis syn_preserve = 1 */;
    reg       is_sample_s0 /* synthesis syn_preserve = 1 */;
    reg       is_sample_s1 /* synthesis syn_preserve = 1 */;
    reg       is_spd_s0    /* synthesis syn_preserve = 1 */;
    reg       is_spd_s1    /* synthesis syn_preserve = 1 */;
    reg       is_spd_s2    /* synthesis syn_preserve = 1 */;
    reg       is_spd_s3    /* synthesis syn_preserve = 1 */;
    wire [55:0] allm_sb = allm_t ? ALLM_SB0 : ALLM_SB0_OFF;
    wire [55:0] gcp_sb  = avmute_t ? GCP_SET : GCP_CLR;
    // Replicate load enable across packet sub-registers to slash CE fanout at 178+ MHz.
    reg       chosen_h   /* synthesis syn_preserve = 1 */;
    reg       chosen_s0a /* synthesis syn_preserve = 1 */;
    reg       chosen_s0b /* synthesis syn_preserve = 1 */;
    reg       chosen_s1a /* synthesis syn_preserve = 1 */;
    reg       chosen_s1b /* synthesis syn_preserve = 1 */;
    reg       chosen_s2a /* synthesis syn_preserve = 1 */;
    reg       chosen_s2b /* synthesis syn_preserve = 1 */;
    reg       chosen_s3a /* synthesis syn_preserve = 1 */;
    reg       chosen_s3b /* synthesis syn_preserve = 1 */;
    function [7:0] ecc1(input [7:0] e, input b);
        ecc1 = {1'b0, e[7:1]} ^ (e[0] ^ b ? 8'h83 : 8'h00);
    endfunction
    reg  [23:0] head;
    reg  [55:0] sub0, sub1, sub2, sub3;
    reg  [7:0]  head_ecc, ecc0, ecc1r, ecc2, ecc3;
    reg  [4:0]  step;
    reg         head_tail, sub_tail;    // now sending the correction bytes
    // N = 6144 (20'h01800) for 48 kHz, N = 4096 (20'h01000) for 32 kHz: switched atomically with IEC CS at frame==0.
    wire [19:0] n_eff     = {N[19:12], aud_32k_blk ? 1'b0 : N[11], N[10:0]};
    wire [5:0]  acr_limit = aud_32k_blk ? 6'd31 : 6'd47;
    wire [55:0] clock_sub = {n_eff[7:0], n_eff[15:8], 4'd0, n_eff[19:16], cts[7:0], cts[15:8], 4'd0, cts[19:16], 8'h00};
    always @(posedge clk) begin
        // HDMI 1.4b Auto Game Mode & Underscan: PB1=0x12 (S=10), PB3=0x88/0x84 (ITC=1, Q=10/01), PB5=0x30 (CN=11).
        avi_sum       <= 8'h00 - (8'h82 + 8'h02 + 8'h0d + 8'h12 + (tv_range_t ? 8'h84 : 8'h88) + 8'h30) - shape_t - code_t;
        line_new      <= p_start && odd_pkt;
        y_is_0        <= y_pkt == 11'd0;
        y_is_4        <= y_pkt == 11'd4;
        want_avi_hit  <= y_pkt == 11'd1;
        want_snd_hit  <= y_pkt == 11'd2;
        want_spd_hit  <= y_pkt == 11'd3;
        want_allm_hit <= y_is_4 && (allm_t || allm_clr != 2'd0);
        want_gcp_hit  <= y_is_0 && (avmute_t || avmute_clr != 2'd0);
        allm_prev     <= allm_t;
        avmute_prev   <= avmute_t;
        allm_fall     <= allm_prev && !allm_t;
        avmute_fall   <= avmute_prev && !avmute_t;
        // Exact 1000 Hz ACR rate at ALL resolutions & sample rates, plus >=585 Hz silent fallback.
        if (strobe_r) begin
            line_no_aud <= 7'd0;
            if (acr_cnt >= acr_limit) begin acr_cnt <= 6'd0; want_clock <= 1'b1; end
            else acr_cnt <= acr_cnt + 6'd1;
        end else if (line_new) begin
            if (line_no_aud == 7'd63) begin line_no_aud <= 7'd0; want_clock <= 1'b1; end
            else line_no_aud <= line_no_aud + 7'd1;
        end
        if (allm_fall) allm_clr <= 2'd2;
        else if (line_new && y_is_4 && allm_clr != 2'd0) allm_clr <= allm_clr - 2'd1;
        if (avmute_fall) avmute_clr <= 2'd2;
        else if (line_new && y_is_0 && avmute_clr != 2'd0) avmute_clr <= avmute_clr - 2'd1;
        if (line_new && want_avi_hit)  want_avi   <= 1'b1;
        if (line_new && want_snd_hit)  want_sound <= 1'b1;
        if (line_new && want_spd_hit)  want_spd   <= 1'b1;
        if (line_new && want_allm_hit) want_allm  <= 1'b1;
        if (line_new && want_gcp_hit)  want_gcp   <= 1'b1;
        chosen     <= 1'b0;
        chosen_h   <= 1'b0;
        chosen_s0a <= 1'b0; chosen_s0b <= 1'b0;
        chosen_s1a <= 1'b0; chosen_s1b <= 1'b0;
        chosen_s2a <= 1'b0; chosen_s2b <= 1'b0;
        chosen_s3a <= 1'b0; chosen_s3b <= 1'b0;
        if (prepare) begin
            chosen     <= 1'b1;
            chosen_h   <= 1'b1;
            chosen_s0a <= 1'b1; chosen_s0b <= 1'b1;
            chosen_s1a <= 1'b1; chosen_s1b <= 1'b1;
            chosen_s2a <= 1'b1; chosen_s2b <= 1'b1;
            chosen_s3a <= 1'b1; chosen_s3b <= 1'b1;
            is_sample    <= pair_ready;
            is_sample_s0 <= pair_ready;
            is_sample_s1 <= pair_ready;
            is_gcp       <= !pair_ready && want_gcp;
            is_gcp_s0    <= !pair_ready && want_gcp;
            is_gcp_s1    <= !pair_ready && want_gcp;
            is_gcp_s2    <= !pair_ready && want_gcp;
            is_gcp_s3    <= !pair_ready && want_gcp;
            is_clock     <= !pair_ready && !want_gcp && want_clock;
            is_clock_s0  <= !pair_ready && !want_gcp && want_clock;
            is_clock_s1  <= !pair_ready && !want_gcp && want_clock;
            is_clock_s2  <= !pair_ready && !want_gcp && want_clock;
            is_clock_s3  <= !pair_ready && !want_gcp && want_clock;
            is_avi       <= !pair_ready && !want_gcp && !want_clock && want_avi;
            is_sound     <= !pair_ready && !want_gcp && !want_clock && !want_avi && want_sound;
            is_spd       <= !pair_ready && !want_gcp && !want_clock && !want_avi && !want_sound && want_spd;
            is_spd_s0    <= !pair_ready && !want_gcp && !want_clock && !want_avi && !want_sound && want_spd;
            is_spd_s1    <= !pair_ready && !want_gcp && !want_clock && !want_avi && !want_sound && want_spd;
            is_spd_s2    <= !pair_ready && !want_gcp && !want_clock && !want_avi && !want_sound && want_spd;
            is_spd_s3    <= !pair_ready && !want_gcp && !want_clock && !want_avi && !want_sound && want_spd;
            is_allm      <= !pair_ready && !want_gcp && !want_clock && !want_avi && !want_sound && !want_spd && want_allm;
        end
        if (chosen) begin
            if (is_gcp)   want_gcp   <= 1'b0;
            if (is_clock) want_clock <= 1'b0;
            if (is_avi)   want_avi   <= 1'b0;
            if (is_sound) want_sound <= 1'b0;
            if (is_spd)   want_spd   <= 1'b0;
            if (is_allm)  want_allm  <= 1'b0;
        end
        if (reset) begin
            {want_clock, want_avi, want_sound, want_spd, want_allm, want_gcp} <= 6'd0;
            allm_clr <= 2'd0; avmute_clr <= 2'd0; allm_prev <= 1'b0; avmute_prev <= 1'b0;
            y_is_0 <= 1'b0; y_is_4 <= 1'b0; allm_fall <= 1'b0; avmute_fall <= 1'b0;
            acr_cnt <= 6'd0; line_no_aud <= 7'd0;
        end

        loaded <= chosen;
        if (chosen_h)
            head <= is_sample ? {3'b000, block_start, 4'b0000, 8'h03, 8'h02} : is_gcp ? 24'h000003
                  : is_clock ? 24'h000001 : is_avi ? 24'h0d0282 : is_sound ? 24'h0a0184
                  : is_spd ? 24'h190183 : is_allm ? 24'h050181 : 24'h000000;
        else if (island_h && even_pkt)
            head <= {1'b0, head[23:1]};

        if (chosen_s0a)
            sub0[27:0] <= is_sample_s0 ? {4'h0, l0, 8'h00} : is_gcp_s0 ? gcp_sb[27:0] : is_clock_s0 ? clock_sub[27:0]
                        : is_avi ? {tv_range_t ? 4'h4 : 4'h8, shape_t, 8'h12, avi_sum}
                        : is_sound ? {12'd0, 8'h01, SND_SUM}
                        : is_spd_s0 ? SPD_SB0[27:0] : is_allm ? allm_sb[27:0] : 28'd0;
        else if (island_s0a && even_pkt)
            sub0[27:0] <= {sub0[29:28], sub0[27:2]};
        if (chosen_s0b)
            sub0[55:28] <= is_sample_s0 ? {pr0, status0, 2'b00, pl0, status0, 2'b00, r0, 4'h0} : is_gcp_s0 ? gcp_sb[55:28]
                         : is_clock_s0 ? clock_sub[55:28] : is_avi ? {8'h00, 8'h30, code_t, 4'h8}
                         : is_spd_s0 ? SPD_SB0[55:28] : is_allm ? allm_sb[55:28] : 28'd0;
        else if (island_s0b && even_pkt)
            sub0[55:28] <= {2'b00, sub0[55:30]};
        if (chosen_s1a)
            sub1[27:0] <= is_sample_s1 ? {4'h0, l1, 8'h00} : is_gcp_s1 ? gcp_sb[27:0] : is_clock_s1 ? clock_sub[27:0]
                        : is_spd_s1 ? SPD_SB1[27:0] : 28'd0;
        else if (island_s1a && even_pkt)
            sub1[27:0] <= {sub1[29:28], sub1[27:2]};
        if (chosen_s1b)
            sub1[55:28] <= is_sample_s1 ? {pr1, status1, 2'b00, pl1, status1, 2'b00, r1, 4'h0} : is_gcp_s1 ? gcp_sb[55:28]
                         : is_clock_s1 ? clock_sub[55:28] : is_spd_s1 ? SPD_SB1[55:28] : 28'd0;
        else if (island_s1b && even_pkt)
            sub1[55:28] <= {2'b00, sub1[55:30]};
        if (chosen_s2a)
            sub2[27:0] <= is_gcp_s2 ? gcp_sb[27:0] : is_clock_s2 ? clock_sub[27:0] : is_spd_s2 ? SPD_SB2[27:0] : 28'd0;
        else if (island_s2a && even_pkt)
            sub2[27:0] <= {sub2[29:28], sub2[27:2]};
        if (chosen_s2b)
            sub2[55:28] <= is_gcp_s2 ? gcp_sb[55:28] : is_clock_s2 ? clock_sub[55:28] : is_spd_s2 ? SPD_SB2[55:28] : 28'd0;
        else if (island_s2b && even_pkt)
            sub2[55:28] <= {2'b00, sub2[55:30]};
        if (chosen_s3a)
            sub3[27:0] <= is_gcp_s3 ? gcp_sb[27:0] : is_clock_s3 ? clock_sub[27:0] : is_spd_s3 ? SPD_SB3[27:0] : 28'd0;
        else if (island_s3a && even_pkt)
            sub3[27:0] <= {sub3[29:28], sub3[27:2]};
        if (chosen_s3b)
            sub3[55:28] <= is_gcp_s3 ? gcp_sb[55:28] : is_clock_s3 ? clock_sub[55:28] : is_spd_s3 ? SPD_SB3[55:28] : 28'd0;
        else if (island_s3b && even_pkt)
            sub3[55:28] <= {2'b00, sub3[55:30]};

        if (chosen_h) begin
            head_ecc <= 0; ecc0 <= 0; ecc1r <= 0; ecc2 <= 0; ecc3 <= 0;
            step <= 0; head_tail <= 0; sub_tail <= 0;
        end else if (island_h && even_pkt) begin
            step      <= step + 5'd1;
            head_tail <= step >= 5'd23;
            sub_tail  <= step >= 5'd27;
            head_ecc <= head_tail ? {1'b0, head_ecc[7:1]} : ecc1(head_ecc, head[0]);
            ecc0  <= sub_tail ? {2'b00, ecc0[7:2]}  : ecc1(ecc1(ecc0, sub0[0]), sub0[1]);
            ecc1r <= sub_tail ? {2'b00, ecc1r[7:2]} : ecc1(ecc1(ecc1r, sub1[0]), sub1[1]);
            ecc2  <= sub_tail ? {2'b00, ecc2[7:2]}  : ecc1(ecc1(ecc2, sub2[0]), sub2[1]);
            ecc3  <= sub_tail ? {2'b00, ecc3[7:2]}  : ecc1(ecc1(ecc3, sub3[0]), sub3[1]);
        end
    end
    wire       head_bit = head_tail ? head_ecc[0] : head[0];
    wire [1:0] b0 = sub_tail ? ecc0[1:0]  : sub0[1:0];
    wire [1:0] b1 = sub_tail ? ecc1r[1:0] : sub1[1:0];
    wire [1:0] b2 = sub_tail ? ecc2[1:0]  : sub2[1:0];
    wire [1:0] b3 = sub_tail ? ecc3[1:0]  : sub3[1:0];

    // ------------------------------------------------------------ stage 3: the 4-bit words of blanking
    // kind: 0 control, 1 picture, 2 island, 3 island guard, 4 picture guard
    reg       sound_on_t /* synthesis syn_preserve = 1 */ = 1'b1;
    reg [2:0] kind;
    reg [3:0] w0, w1, w2;
    wire      vs_out = v_neg_t ? !vs : vs;
    always @(posedge clk) begin
        // Only change HDMI/DVI sound_on_t outside active Data Island / guard zones to prevent torn packets.
        if (rst_tx || (!in_island_zone && !video_pre && !video_guard))
            sound_on_t <= sound_on;
        kind <= active ? 3'd1 : !sound_on_t ? 3'd0 : island ? 3'd2 : island_guard ? 3'd3 : video_guard ? 3'd4 : 3'd0;
        if (island && sound_on_t) begin
            w0 <= {!island_first, head_bit, vs_out, hs};
            w1 <= {b3[0], b2[0], b1[0], b0[0]};
            w2 <= {b3[1], b2[1], b1[1], b0[1]};
        end else begin
            w0 <= {2'b11, vs_out, hs};
            w1 <= {3'b000, sound_on_t && (video_pre || island_pre)};
            w2 <= {3'b000, sound_on_t && island_pre};
        end
    end

    // ------------------------------------------------------------ line up with the picture
    localparam WAIT = PICTURE_DELAY - 3;
    // A pure delay of WAIT clocks. The long one of the whole chip is kept in one block RAM (15 bits x 65 would
    // otherwise take ~975 flip-flops): a ring where the write pointer stays WAIT-2 ahead of the read pointer, then
    // two output registers. Short delays (the other tops and the bench, WAIT = 1) stay plain registers.
    wire [14:0] now;
    generate
        if (WAIT >= 3 && WAIT <= 128) begin : ring
            reg [14:0] line_up [0:127] /* synthesis syn_ramstyle = "block_ram" */;
            reg [6:0]  lu_wr = WAIT - 2;
            reg [6:0]  lu_rd = 7'd0;
            reg [14:0] lu_q, lu_out;
            always @(posedge clk) begin
                line_up[lu_wr] <= {kind, w2, w1, w0};
                lu_wr  <= lu_wr + 7'd1;
                lu_rd  <= lu_rd + 7'd1;
                lu_q   <= line_up[lu_rd];
                lu_out <= lu_q;
            end
            assign now = lu_out;
        end else begin : plain
            reg [14:0] line_up [0:WAIT] /* synthesis syn_srlstyle = "registers" */;
            always @* line_up[0] = {kind, w2, w1, w0};
            genvar lu_i;
            for (lu_i = 0; lu_i < WAIT; lu_i = lu_i + 1) begin : lu_stg
                always @(posedge clk) line_up[lu_i + 1] <= line_up[lu_i];
            end
            assign now = line_up[WAIT];
        end
    endgenerate

    // The words reach the last step of a lane 6 clocks after rgb.
    // Replicated once_* flags keep fanout from ~58 down to <=15 per copy.
    wire once_tx = PICTURE_DELAY & 1 ? odd_out : even_out;
    wire once_l0 = PICTURE_DELAY & 1 ? odd_l0  : even_l0;
    wire once_l1 = PICTURE_DELAY & 1 ? odd_l1  : even_l1;
    wire once_l2 = PICTURE_DELAY & 1 ? odd_l2  : even_l2;
    wire [9:0] out0, out1, out2;
    tmds_lane #(0) lane0 (clk, once_l0, now[14:12], now[3:0],  rgb[7:0],   out0);
    tmds_lane #(1) lane1 (clk, once_l1, now[14:12], now[7:4],  rgb[15:8],  out1);
    tmds_lane #(2) lane2 (clk, once_l2, now[14:12], now[11:8], rgb[23:16], out2);

    // ------------------------------------------------------------ each bit once, or twice in two halves
    function [9:0] twice(input [4:0] b);
        twice = {b[4], b[4], b[3], b[3], b[2], b[2], b[1], b[1], b[0], b[0]};
    endfunction
    wire late = once_tx;                // the second clock of a word that lasts two
    always @(posedge clk) begin
        tmds0      <= !half_out ? out0 : late ? twice(out0[9:5]) : twice(out0[4:0]);
        tmds1      <= !half_out ? out1 : late ? twice(out1[9:5]) : twice(out1[4:0]);
        tmds2      <= !half_out ? out2 : late ? twice(out2[9:5]) : twice(out2[4:0]);
        tmds_clock <= !half_out ? 10'b0000011111 : late ? 10'b0000000000 : 10'b1111111111;
    end
endmodule

// One of the three pairs: 8 bits of picture or 4 bits of blanking to 10 bits, in 6 clocks.
module tmds_lane #(parameter LANE = 0) (
    input  wire       clk,
    input  wire       once,             // 1 in one clock of each word at step 6
    input  wire [2:0] kind,
    input  wire [3:0] word,
    input  wire [7:0] color,
    output reg  [9:0] out
);
    // 1: how many ones (syn_preserve stops Gowin retiming from folding stage 1+2 back together)
    reg [7:0] c1;
    reg [2:0] low1  /* synthesis syn_preserve = 1 */;
    reg [2:0] high1 /* synthesis syn_preserve = 1 */;
    reg [2:0] kind1 /* synthesis syn_srlstyle = "registers", syn_preserve = 1 */;
    reg [3:0] word1 /* synthesis syn_srlstyle = "registers", syn_preserve = 1 */;
    always @(posedge clk) begin
        c1    <= color;
        low1  <= color[0] + color[1] + color[2] + color[3];
        high1 <= color[4] + color[5] + color[6] + color[7];
        kind1 <= kind; word1 <= word;
    end
    // 2: xor or xnor
    reg [7:0] c2;
    reg [2:0] kind2 /* synthesis syn_srlstyle = "registers", syn_preserve = 1 */;
    reg [3:0] word2 /* synthesis syn_srlstyle = "registers", syn_preserve = 1 */;
    reg       xnor2;
    wire [3:0] ones1 = low1 + high1;
    always @(posedge clk) begin
        xnor2 <= ones1 > 4 || (ones1 == 4 && !c1[0]);
        c2 <= c1; kind2 <= kind1; word2 <= word1;
    end
    // 3: fewest changes. Precompute TERC4 and control codes from word2 so stage 4 is just a 4:1 mux.
    reg [8:0] m3;
    reg [2:0] kind3 /* synthesis syn_srlstyle = "registers", syn_preserve = 1 */;
    reg [9:0] terc3 /* synthesis syn_srlstyle = "registers", syn_preserve = 1 */;
    reg [9:0] control3 /* synthesis syn_srlstyle = "registers", syn_preserve = 1 */;
    reg [9:0] terc_comb, control_comb;
    always @* begin
        case (word2)
            4'h0: terc_comb = 10'b1010011100; 4'h1: terc_comb = 10'b1001100011;
            4'h2: terc_comb = 10'b1011100100; 4'h3: terc_comb = 10'b1011100010;
            4'h4: terc_comb = 10'b0101110001; 4'h5: terc_comb = 10'b0100011110;
            4'h6: terc_comb = 10'b0110001110; 4'h7: terc_comb = 10'b0100111100;
            4'h8: terc_comb = 10'b1011001100; 4'h9: terc_comb = 10'b0100111001;
            4'ha: terc_comb = 10'b0110011100; 4'hb: terc_comb = 10'b1011000110;
            4'hc: terc_comb = 10'b1010001110; 4'hd: terc_comb = 10'b1001110001;
            4'he: terc_comb = 10'b0101100011; default: terc_comb = 10'b1011000011;
        endcase
        case (word2[1:0])
            2'b00: control_comb = 10'b1101010100; 2'b01: control_comb = 10'b0010101011;
            2'b10: control_comb = 10'b0101010100; default: control_comb = 10'b1010101011;
        endcase
    end
    always @(posedge clk) begin
        m3 <= {!xnor2, ^c2[7:0] ^ xnor2, ^c2[6:0], ^c2[5:0] ^ xnor2, ^c2[4:0],
               ^c2[3:0] ^ xnor2, ^c2[2:0], ^c2[1:0] ^ xnor2, c2[0]};
        kind3    <= kind2;
        terc3    <= terc_comb;
        control3 <= control_comb;
    end
    // 3b: register popcount halves (low3/high3) to break the 7-level m3->d4 path.
    reg [8:0] m3b;
    reg [2:0] low3b  /* synthesis syn_preserve = 1 */;
    reg [2:0] high3b /* synthesis syn_preserve = 1 */;
    reg [2:0] kind3b /* synthesis syn_srlstyle = "registers", syn_preserve = 1 */;
    reg [9:0] terc3b /* synthesis syn_srlstyle = "registers", syn_preserve = 1 */;
    reg [9:0] control3b /* synthesis syn_srlstyle = "registers", syn_preserve = 1 */;
    always @(posedge clk) begin
        m3b       <= m3;
        low3b     <= m3[0] + m3[1] + m3[2] + m3[3];
        high3b    <= m3[4] + m3[5] + m3[6] + m3[7];
        kind3b    <= kind3;
        terc3b    <= terc3;
        control3b <= control3;
    end
    // 4: ones minus zeros, halved: -4 to 4. Select blanking symbol with a shallow local mux.
    reg [8:0]        m4;
    reg signed [3:0] d4;
    reg              zero4;
    reg              picture4 /* synthesis syn_preserve = 1 */;
    reg [9:0]        other4;
    wire [3:0] ones3 = {1'b0, low3b} + {1'b0, high3b};
    always @(posedge clk) begin
        m4       <= m3b;
        d4       <= ones3 - 4'd4;
        zero4    <= ones3 == 4'd4;
        picture4 <= kind3b == 3'd1;
        case (kind3b)
            3'd2:    other4 <= terc3b;
            3'd3:    other4 <= LANE == 0 ? terc3b : 10'b0100110011;
            3'd4:    other4 <= LANE == 1 ? 10'b0100110011 : 10'b1011001100;
            default: other4 <= control3b;
        endcase
    end
    // 5: precompute flip and balance delta for all three disparity cases (zero/balanced, >0, <0)
    //    plus negated deltas so stage 6 checks bal_zero without waiting for the 4-bit add carry.
    reg [8:0]        m5;
    reg signed [3:0] delta_pos5, delta_neg5, delta_bal5;
    reg signed [3:0] neg_dpos5, neg_dneg5;
    reg              dbal_zero5;
    reg              flip_pos5, flip_neg5, flip_bal5;
    reg              zero5;
    reg              picture5 /* synthesis syn_preserve = 1 */;
    reg [9:0]        other5;
    wire signed [3:0] d_plain  = d4 - {3'b000, !m4[8]};
    wire signed [3:0] d_flip   = {3'b000, m4[8]} - d4;
    wire signed [3:0] d_equal  = m4[8] ? d4 : -d4;
    wire signed [3:0] dpos5_c  = !d4[3] ? d_flip : d_plain;
    wire signed [3:0] dneg5_c  =  d4[3] ? d_flip : d_plain;
    always @(posedge clk) begin
        m5         <= m4;
        flip_pos5  <= !d4[3];
        flip_neg5  <= d4[3];
        flip_bal5  <= !m4[8];
        delta_pos5 <= dpos5_c;
        delta_neg5 <= dneg5_c;
        neg_dpos5  <= -dpos5_c;
        neg_dneg5  <= -dneg5_c;
        delta_bal5 <= d_equal;
        dbal_zero5 <= d_equal == 4'sd0;
        zero5      <= zero4;
        picture5   <= picture4;
        other5     <= other4;
    end
    // 6: keep as many ones as zeros on the wire. `balance` is the running excess, halved.
    //    Compute candidate sums and next bal_zero in parallel to break the critical loop.
    reg signed [3:0] balance = 4'sd0;
    reg              bal_zero = 1'b1;
    wire signed [3:0] sum_pos = balance + delta_pos5;
    wire signed [3:0] sum_neg = balance + delta_neg5;
    wire              flip_s  = (bal_zero || zero5) ? flip_bal5 : balance[3] ? flip_neg5 : flip_pos5;
    wire signed [3:0] next_b  = zero5 ? balance : bal_zero ? delta_bal5 : balance[3] ? sum_neg : sum_pos;
    wire              next_b_zero = zero5 ? bal_zero : bal_zero ? dbal_zero5
                                  : balance[3] ? (balance == neg_dneg5) : (balance == neg_dpos5);
    always @(posedge clk) if (once) begin
        if (!picture5) begin
            out      <= other5;
            balance  <= 4'sd0;
            bal_zero <= 1'b1;
        end else begin
            out      <= {flip_s, m5[8], flip_s ? ~m5[7:0] : m5[7:0]};
            balance  <= next_b;
            bal_zero <= next_b_zero;
        end
    end
endmodule
