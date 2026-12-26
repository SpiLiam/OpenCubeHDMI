// SPDX-FileCopyrightText: 2026 SpiLiam
// SPDX-License-Identifier: CERN-OHL-S-2.0
// Source: https://github.com/SpiLiam/OpenCubeHDMI
// HDMI transmitter for 1920x1080 at 50 or 60 Hz with stereo sound, in small pipelined
// steps so that it holds 148.5 MHz in a Gowin GW5A.
//
// The picture source sees (x, y) and must answer with rgb PICTURE_DELAY clocks
// later. Every blanking line carries one data island of two packets:
//   1st: a sound sample, or nothing      2nd: clock, picture or sound information
module hdmi_tx #(
    parameter PICTURE_DELAY = 4,
    // 128 x fs = pixel clock x N / cts
    parameter [19:0] N = 20'd6144
) (
    input  wire        clk,
    input  wire        reset,
    input  wire [11:0] h_total,        // clocks a line: 2200 at 60 Hz, 2640 at 50, or a little off
    input  wire [10:0] v_total,        // lines a picture: 1125
    input  wire [4:0]  extra,          // so many lines of blanking last one clock more, to keep in step with a source
    input  wire        fifty,          // what to tell the screen: 50 Hz
    input  wire        restart,        // jump to the start of the last line of blanking
    input  wire        sound_on,       // 0: plain DVI, for finding out what a screen refuses
    output reg  [11:0] x,
    output reg  [10:0] y,
    input  wire [23:0] rgb,
    input  wire [19:0] cts,
    input  wire        sample_strobe,  // one clock per sound sample
    input  wire [15:0] left,
    input  wire [15:0] right,
    output wire [9:0]  tmds0,          // blue, green, red; bit 0 leaves first
    output wire [9:0]  tmds1,
    output wire [9:0]  tmds2
);
    localparam H_ACTIVE = 1920;
    localparam V_ACTIVE = 1080, V_SYNC = 1084, V_SYNC_END = 1089;
    // data island: preamble 8, guard 2, two packets of 32, guard 2
    localparam I_PREAMBLE = 1928, I_GUARD = 1936, I_DATA = 1938, I_GUARD2 = 2002, I_END = 2004;

    // ------------------------------------------------------------ position
    reg        last_x, last_y, longer;
    reg [11:0] h_end, h_sync, h_sync_end, h_pre, h_guard;
    always @(posedge clk) begin
        h_sync     <= h_total - 12'd192;
        h_sync_end <= h_total - 12'd148;
        h_pre      <= h_total - 12'd10;
        h_guard    <= h_total - 12'd2;
        longer     <= y >= 11'd1090 && y < 11'd1090 + {6'd0, extra};
        h_end      <= longer ? h_total - 12'd1 : h_total - 12'd2;
        last_x     <= x == h_end;
        last_y     <= y == v_total - 11'd1;
        if (reset) begin
            x <= 0; y <= 0;
        end else if (restart) begin
            x <= 0; y <= v_total - 11'd1;
            last_x <= 1'b0;
        end else if (last_x) begin
            x <= 0;
            y <= last_y ? 11'd0 : y + 11'd1;
        end else
            x <= x + 12'd1;
    end

    // ------------------------------------------------------------ what each clock sends (stage 1)
    reg hs, vs, active, video_pre, video_guard, island_pre, island_guard, island, island_first, packet_start, next_line_active;
    reg vs_line;
    always @(posedge clk) begin
        next_line_active <= last_y || y < V_ACTIVE - 1;
        if (reset) vs_line <= 1'b0;
        else if (x == h_sync - 12'd1) vs_line <= y >= V_SYNC && y < V_SYNC_END;  // changes with the horizontal sync
        hs           <= x >= h_sync && x < h_sync_end;
        vs           <= vs_line;
        active       <= x < H_ACTIVE && y < V_ACTIVE;
        video_pre    <= x >= h_pre && x < h_guard && next_line_active;
        video_guard  <= x >= h_guard && next_line_active;
        island_pre   <= x >= I_PREAMBLE && x < I_GUARD;
        island_guard <= (x >= I_GUARD && x < I_DATA) || (x >= I_GUARD2 && x < I_END);
        island       <= x >= I_DATA && x < I_GUARD2;
        island_first <= x == I_DATA;
        packet_start <= x == I_DATA || x == I_DATA + 32;
    end

    // ------------------------------------------------------------ sound samples
    // At most one sample a line: 48000 a second for 67500 lines.
    reg [15:0] left_held, right_held;
    reg        sample_new, sample_waiting;
    reg        load_first, load_second, prepare, taken;
    always @(posedge clk) begin
        prepare     <= x == H_ACTIVE;        // the packets of this line are chosen here...
        load_first  <= x == I_DATA - 2;      // ...and enter the shift registers here
        load_second <= x == I_DATA + 30;
        taken       <= prepare && sample_waiting;
        sample_new  <= sample_strobe;        // one clock later: its parity must be ready too
        if (reset)              sample_waiting <= 1'b0;
        else if (sample_new)    sample_waiting <= 1'b1;
        else if (prepare)       sample_waiting <= 1'b0;
        if (sample_strobe) begin
            left_held  <= left;
            right_held <= right;
        end
    end

    // Channel status, 192 bits, one a sample: consumer, linear PCM, copying allowed,
    // 48 kHz (bit 25), 16-bit words (bit 33).
    reg [7:0] frame;
    reg       status, block_start;
    always @(posedge clk) begin
        if (reset)      frame <= 8'd0;
        else if (taken) frame <= frame == 8'd191 ? 8'd0 : frame + 8'd1;
        status      <= frame == 8'd2 || frame == 8'd25 || frame == 8'd33;
        block_start <= frame == 8'd0;
    end

    reg parity_l, parity_r;
    always @(posedge clk) begin
        parity_l <= ^left_held ^ status;
        parity_r <= ^right_held ^ status;
    end

    // ------------------------------------------------------------ packets
    reg [23:0] first_head, second_head;
    reg [55:0] first_sub, second_sub0, second_sub1;
    reg        second_same;  // the four parts are alike (clock packet)
    localparam [7:0] AVI_SUM = 8'h00 - (8'h82 + 8'h02 + 8'h0d + 8'h10 + 8'h28 + 8'h08 + 8'h10);
    localparam [7:0] SND_SUM = 8'h00 - (8'h84 + 8'h01 + 8'h0a + 8'h01);
    reg is_clock, is_avi, is_sound_info;
    always @(posedge clk) begin
        is_clock      <= y[5:0] == 6'd5;
        is_avi        <= y == 11'd1090;
        is_sound_info <= y == 11'd1091;
        if (prepare) begin
            first_head <= sample_waiting ? {3'b000, block_start, 4'b0000, 8'h01, 8'h02} : 24'h000000;
            first_sub  <= sample_waiting ? {parity_r, status, 2'b00, parity_l, status, 2'b00,
                                            right_held, 8'h00, left_held, 8'h00} : 56'd0;
            second_same <= is_clock;
            second_sub1 <= 56'd0;
            if (is_clock) begin
                second_head <= 24'h000001;
                second_sub0 <= {N[7:0], N[15:8], 4'd0, N[19:16], cts[7:0], cts[15:8], 4'd0, cts[19:16], 8'h00};
            end else if (is_avi) begin       // RGB 0-255, 16:9, picture code 16 or 31
                second_head <= 24'h0d0282;
                second_sub0 <= {8'h00, 8'h00, fifty ? 8'h1f : 8'h10, 8'h08, 8'h28, 8'h10, fifty ? AVI_SUM - 8'd15 : AVI_SUM};
            end else if (is_sound_info) begin // two channels
                second_head <= 24'h0a0184;
                second_sub0 <= {40'd0, 8'h01, SND_SUM};
            end else begin
                second_head <= 24'h000000;
                second_sub0 <= 56'd0;
            end
        end
    end

    // Shift registers with the error correction computed on the way out.
    function [7:0] ecc1(input [7:0] e, input b);
        ecc1 = {1'b0, e[7:1]} ^ (e[0] ^ b ? 8'h83 : 8'h00);
    endfunction

    reg  [23:0] head;
    reg  [55:0] sub0, sub1, sub3;            // sub3 stands for the 3rd and the 4th
    reg  [7:0]  head_ecc, ecc0, ecc1r, ecc3;
    reg  [4:0]  step;
    reg         head_tail, sub_tail;         // now sending the correction bytes
    reg         load, second;                // the next packet is made ready well before it is loaded
    reg  [23:0] next_head;
    reg  [55:0] next_sub0, next_sub1, next_sub3;
    always @(posedge clk) begin
        second    <= load || (second && !prepare);
        next_head <= second ? second_head : first_head;
        next_sub0 <= second ? second_sub0 : first_sub;
        next_sub1 <= !second ? 56'd0 : second_same ? second_sub0 : second_sub1;
        next_sub3 <= !second ? 56'd0 : second_same ? second_sub0 : 56'd0;
        load      <= load_first || load_second;
        if (load) begin
            head <= next_head;
            sub0 <= next_sub0;
            sub1 <= next_sub1;
            sub3 <= next_sub3;
            head_ecc <= 0; ecc0 <= 0; ecc1r <= 0; ecc3 <= 0;
            step <= 0; head_tail <= 0; sub_tail <= 0;
        end else begin
            step      <= step + 5'd1;
            head_tail <= step >= 5'd23;
            sub_tail  <= step >= 5'd27;
            head <= {1'b0, head[23:1]};
            sub0 <= {2'b00, sub0[55:2]};
            sub1 <= {2'b00, sub1[55:2]};
            sub3 <= {2'b00, sub3[55:2]};
            head_ecc <= head_tail ? {1'b0, head_ecc[7:1]} : ecc1(head_ecc, head[0]);
            ecc0  <= sub_tail ? {2'b00, ecc0[7:2]}  : ecc1(ecc1(ecc0, sub0[0]), sub0[1]);
            ecc1r <= sub_tail ? {2'b00, ecc1r[7:2]} : ecc1(ecc1(ecc1r, sub1[0]), sub1[1]);
            ecc3  <= sub_tail ? {2'b00, ecc3[7:2]}  : ecc1(ecc1(ecc3, sub3[0]), sub3[1]);
        end
    end
    wire       head_bit = head_tail ? head_ecc[0] : head[0];
    wire [1:0] b0 = sub_tail ? ecc0[1:0]  : sub0[1:0];
    wire [1:0] b1 = sub_tail ? ecc1r[1:0] : sub1[1:0];
    wire [1:0] b3 = sub_tail ? ecc3[1:0]  : sub3[1:0];

    // ------------------------------------------------------------ stage 2: the 4-bit words of blanking
    // kind: 0 control, 1 picture, 2 island, 3 island guard, 4 picture guard
    reg [2:0] kind2;
    reg [3:0] w0, w1, w2;
    always @(posedge clk) begin
        kind2 <= active ? 3'd1 : !sound_on ? 3'd0 : island ? 3'd2 : island_guard ? 3'd3 : video_guard ? 3'd4 : 3'd0;
        if (island && sound_on) begin
            w0 <= {!island_first, head_bit, vs, hs};
            w1 <= {b3[0], b3[0], b1[0], b0[0]};
            w2 <= {b3[1], b3[1], b1[1], b0[1]};
        end else begin
            w0 <= {2'b11, vs, hs};
            w1 <= {3'b000, sound_on && (video_pre || island_pre)};
            w2 <= {3'b000, sound_on && island_pre};
        end
    end

    // ------------------------------------------------------------ line up with the picture
    // The picture answers PICTURE_DELAY clocks after (x, y); blanking is ready after 2.
    localparam WAIT = PICTURE_DELAY - 2;
    // plain registers: the Gowin tool would otherwise make slower shift memories of these and of the ones in tmds_lane
    reg [14:0] line_up [0:WAIT] /* synthesis syn_srlstyle = "registers" */;
    integer i;
    always @* line_up[0] = {kind2, w2, w1, w0};
    always @(posedge clk) for (i = 0; i < WAIT; i = i + 1) line_up[i + 1] <= line_up[i];
    wire [14:0] now = line_up[WAIT];

    tmds_lane #(0) lane0 (clk, now[14:12], now[3:0],  rgb[7:0],   tmds0);
    tmds_lane #(1) lane1 (clk, now[14:12], now[7:4],  rgb[15:8],  tmds1);
    tmds_lane #(2) lane2 (clk, now[14:12], now[11:8], rgb[23:16], tmds2);
endmodule

// One of the three pairs: 8 bits of picture or 4 bits of blanking to 10 bits, in 5 clocks.
module tmds_lane #(parameter LANE = 0) (
    input  wire       clk,
    input  wire [2:0] kind,
    input  wire [3:0] word,
    input  wire [7:0] color,
    output reg  [9:0] out
);
    // 1: how many ones
    reg [7:0] c1;
    reg [2:0] low1, high1;
    reg [2:0] kind1 /* synthesis syn_srlstyle = "registers" */;
    reg [3:0] word1 /* synthesis syn_srlstyle = "registers" */;
    always @(posedge clk) begin
        c1    <= color;
        low1  <= color[0] + color[1] + color[2] + color[3];
        high1 <= color[4] + color[5] + color[6] + color[7];
        kind1 <= kind; word1 <= word;
    end
    // 2: xor or xnor
    reg [7:0] c2;
    reg [2:0] kind2 /* synthesis syn_srlstyle = "registers" */;
    reg [3:0] word2 /* synthesis syn_srlstyle = "registers" */;
    reg       xnor2;
    wire [3:0] ones1 = low1 + high1;
    always @(posedge clk) begin
        xnor2 <= ones1 > 4 || (ones1 == 4 && !c1[0]);
        c2 <= c1; kind2 <= kind1; word2 <= word1;
    end
    // 3: fewest changes. Bit n is the parity of bits 0..n, inverted on odd n for xnor.
    reg [8:0] m3;
    reg [2:0] kind3 /* synthesis syn_srlstyle = "registers" */;
    reg [3:0] word3 /* synthesis syn_srlstyle = "registers" */;
    always @(posedge clk) begin
        m3 <= {!xnor2, ^c2[7:0] ^ xnor2, ^c2[6:0], ^c2[5:0] ^ xnor2, ^c2[4:0],
               ^c2[3:0] ^ xnor2, ^c2[2:0], ^c2[1:0] ^ xnor2, c2[0]};
        kind3 <= kind2; word3 <= word2;
    end
    // 4: ones minus zeros, halved: -4 to 4. Blanking words become their 10 bits.
    reg [8:0]        m4;
    reg signed [3:0] d4;
    reg              zero4, picture4;
    reg [9:0]        other4;
    wire [2:0] low3  = m3[0] + m3[1] + m3[2] + m3[3];
    wire [2:0] high3 = m3[4] + m3[5] + m3[6] + m3[7];
    wire [3:0] ones3 = low3 + high3;
    reg  [9:0] terc, control;
    always @* begin
        case (word3)
            4'h0: terc = 10'b1010011100; 4'h1: terc = 10'b1001100011;
            4'h2: terc = 10'b1011100100; 4'h3: terc = 10'b1011100010;
            4'h4: terc = 10'b0101110001; 4'h5: terc = 10'b0100011110;
            4'h6: terc = 10'b0110001110; 4'h7: terc = 10'b0100111100;
            4'h8: terc = 10'b1011001100; 4'h9: terc = 10'b0100111001;
            4'ha: terc = 10'b0110011100; 4'hb: terc = 10'b1011000110;
            4'hc: terc = 10'b1010001110; 4'hd: terc = 10'b1001110001;
            4'he: terc = 10'b0101100011; default: terc = 10'b1011000011;
        endcase
        case (word3[1:0])
            2'b00: control = 10'b1101010100; 2'b01: control = 10'b0010101011;
            2'b10: control = 10'b0101010100; default: control = 10'b1010101011;
        endcase
    end
    always @(posedge clk) begin
        m4       <= m3;
        d4       <= ones3 - 4'd4;
        zero4    <= ones3 == 4'd4;
        picture4 <= kind3 == 3'd1;
        case (kind3)
            3'd2:    other4 <= terc;
            3'd3:    other4 <= LANE == 0 ? terc : 10'b0100110011;
            3'd4:    other4 <= LANE == 1 ? 10'b0100110011 : 10'b1011001100;
            default: other4 <= control;
        endcase
    end
    // 5: keep as many ones as zeros on the wire. `balance` is the running excess, halved.
    reg signed [3:0] balance;
    wire balanced = balance == 0 || zero4;
    wire flip     = balanced ? !m4[8] : balance[3] == d4[3];
    wire signed [3:0] step = balanced ? 4'sd0 : flip ? {3'b000, m4[8]} : -{3'b000, !m4[8]};
    always @(posedge clk) begin
        if (!picture4) begin
            out     <= other4;
            balance <= 0;
        end else begin
            out     <= {flip, m4[8], flip ? ~m4[7:0] : m4[7:0]};
            balance <= (flip ? balance - d4 : balance + d4) + step;
        end
    end
endmodule
