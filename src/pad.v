// SPDX-FileCopyrightText: 2026 SpiLiam
// SPDX-License-Identifier: CERN-OHL-S-2.0
// Source: https://github.com/SpiLiam/OpenCubeHDMI
// Listens to the wire between the console and a controller, without ever driving it.
// Uses a 4-sample deglitch filter (rejects 1-3 clock EMI spikes), a self-calibrating
// ratio bit sampler (low_cnt < high_cnt, tolerant of OEM/WaveBird/3rd-party skew and short
// turnarounds), and a disconnect watchdog (~333 ms) that clears stuck buttons on unplug.
module pad #(
    parameter SECOND = 54_000_000
) (
    input  wire        clk54,
    input  wire        wire_in,
    output reg  [15:0] buttons,         // 0 0 0 start y x b a, 1 l r z up down right left
    output reg         answered,        // one clock at each answer
    output reg         connected        // 1 while valid replies arrive within watchdog window
);
    localparam [24:0] WATCHDOG = SECOND / 3;
    initial begin buttons = 16'd0; answered = 1'b0; connected = 1'b0; end

    // 2-FF sync + 4-sample majority/consensus deglitch filter
    reg [1:0]  sync = 2'b11;
    reg [3:0]  filt = 4'hf;
    reg        wire_clean = 1'b1;
    reg        wire_prev = 1'b1;
    reg        in_pkt = 1'b0;
    reg [9:0]  low_cnt = 10'd0;
    reg [12:0] high_cnt = 13'd0;
    reg [6:0]  bits = 7'd0;
    reg [7:0]  question = 8'd0;
    reg [15:0] answer = 16'd0;
    reg [24:0] idle_cnt = 25'd0;

    wire       fall = wire_prev && !wire_clean;
    wire [6:0] bits_final = bits == 7'd127 ? 7'd127 : bits + 7'd1;

    always @(posedge clk54) begin
        sync <= {sync[0], wire_in};
        filt <= {filt[2:0], sync[1]};
        if (&filt)       wire_clean <= 1'b1;
        else if (~|filt) wire_clean <= 1'b0;
        wire_prev <= wire_clean;
        answered  <= 1'b0;

        if (fall) begin
            if (in_pkt) begin
                // Finalize the bit that just ended using self-calibrating low/high ratio.
                if (bits != 7'd127) bits <= bits + 7'd1;
                if (bits < 7'd8)
                    question <= {question[6:0], (low_cnt < high_cnt[9:0]) || |high_cnt[12:10]};
                if (bits >= 7'd25 && bits < 7'd41)
                    answer   <= {answer[14:0], (low_cnt < high_cnt[9:0]) || |high_cnt[12:10]};
            end else begin
                in_pkt <= 1'b1;
                bits   <= 7'd0;
            end
            low_cnt  <= 10'd1;
            high_cnt <= 13'd0;
        end else if (in_pkt) begin
            if (!wire_clean) begin
                if (&low_cnt) begin
                    // Stuck low >19 us: abort invalid packet so watchdog can fire.
                    in_pkt <= 1'b0;
                    bits   <= 7'd0;
                end else
                    low_cnt <= low_cnt + 10'd1;
            end else begin
                if (!(&high_cnt)) high_cnt <= high_cnt + 13'd1;
                if (high_cnt == 13'd5400) begin
                    // 100 us idle high: end of Joybus transaction.
                    in_pkt <= 1'b0;
                    bits   <= 7'd0;
                    if (bits_final == 7'd90 && question == 8'h40 && !answer[15]) begin
                        buttons   <= answer;
                        answered  <= 1'b1;
                        connected <= 1'b1;
                        idle_cnt  <= 25'd0;
                    end
                end
            end
        end else begin
            if (idle_cnt >= WATCHDOG) begin
                buttons   <= 16'd0;
                connected <= 1'b0;
            end else
                idle_cnt <= idle_cnt + 25'd1;
        end
    end
endmodule
