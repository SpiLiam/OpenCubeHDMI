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
    output reg  [3:0]  stick_dir,       // {up, down, right, left} with Schmitt hysteresis
    output reg         answered,        // one clock at each answer
    output reg         connected        // 1 while valid replies arrive within watchdog window
);
    localparam [24:0] WATCHDOG = SECOND / 3;
    initial begin buttons = 16'd0; stick_dir = 4'd0; answered = 1'b0; connected = 1'b0; end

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
    reg [7:0]  poll_mode = 8'd0;
    reg [15:0] answer = 16'd0;
    reg [7:0]  stick_x = 8'd128, stick_y = 8'd128;
    reg [7:0]  center_x = 8'd128, center_y = 8'd128;
    reg        calibrated = 1'b0;
    reg [24:0] idle_cnt = 25'd0;

    wire       fall = wire_prev && !wire_clean;
    wire [6:0] bits_final = bits == 7'd127 ? 7'd127 : bits + 7'd1;
    wire       sample_bit = (low_cnt < high_cnt[9:0]) || |high_cnt[12:10];
    wire [8:0] cx_hi_on  = {1'b0, center_x} + 9'd56;
    wire [8:0] cx_hi_off = {1'b0, center_x} + 9'd36;
    wire [8:0] cx_lo_on  = {1'b0, center_x} > 9'd56 ? {1'b0, center_x} - 9'd56 : 9'd0;
    wire [8:0] cx_lo_off = {1'b0, center_x} > 9'd36 ? {1'b0, center_x} - 9'd36 : 9'd0;
    wire [8:0] cy_hi_on  = {1'b0, center_y} + 9'd56;
    wire [8:0] cy_hi_off = {1'b0, center_y} + 9'd36;
    wire [8:0] cy_lo_on  = {1'b0, center_y} > 9'd56 ? {1'b0, center_y} - 9'd56 : 9'd0;
    wire [8:0] cy_lo_off = {1'b0, center_y} > 9'd36 ? {1'b0, center_y} - 9'd36 : 9'd0;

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
                    question  <= {question[6:0], sample_bit};
                if (bits >= 7'd8 && bits < 7'd16)
                    poll_mode <= {poll_mode[6:0], sample_bit};
                if (bits >= 7'd25 && bits < 7'd41)
                    answer   <= {answer[14:0], sample_bit};
                if (bits >= 7'd41 && bits < 7'd49)
                    stick_x  <= {stick_x[6:0], sample_bit};
                if (bits >= 7'd49 && bits < 7'd57)
                    stick_y  <= {stick_y[6:0], sample_bit};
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
                    if (bits_final == 7'd90 && question == 8'h41 && poll_mode[7:5] == 3'b100) begin
                        // Snoop 0x41 Origin response to auto-calibrate drifted/worn analog sticks.
                        // One byte asked, not three: the same 90 bits, but the answer starts 16 bits earlier.
                        if (answer[15:8] >= 8'd96 && answer[15:8] <= 8'd160) center_x <= answer[15:8];
                        if (answer[7:0]  >= 8'd96 && answer[7:0]  <= 8'd160) center_y <= answer[7:0];
                        calibrated <= 1'b1;
                        idle_cnt   <= 25'd0;
                    end else if (bits_final == 7'd90 && question == 8'h40 && poll_mode <= 8'h04
                                 && !answer[15] && !answer[14] && answer[7]) begin
                        if (!calibrated) begin
                            if (stick_x >= 8'd96 && stick_x <= 8'd160) center_x <= stick_x;
                            if (stick_y >= 8'd96 && stick_y <= 8'd160) center_y <= stick_y;
                            calibrated <= 1'b1;
                        end
                        buttons   <= answer;
                        // Schmitt trigger hysteresis relative to calibrated stick center
                        if ({1'b0, stick_y} > cy_hi_on)       stick_dir[3] <= 1'b1;
                        else if ({1'b0, stick_y} < cy_hi_off) stick_dir[3] <= 1'b0;
                        if ({1'b0, stick_y} < cy_lo_on)       stick_dir[2] <= 1'b1;
                        else if ({1'b0, stick_y} > cy_lo_off) stick_dir[2] <= 1'b0;
                        if ({1'b0, stick_x} > cx_hi_on)       stick_dir[1] <= 1'b1;
                        else if ({1'b0, stick_x} < cx_hi_off) stick_dir[1] <= 1'b0;
                        if ({1'b0, stick_x} < cx_lo_on)       stick_dir[0] <= 1'b1;
                        else if ({1'b0, stick_x} > cx_lo_off) stick_dir[0] <= 1'b0;
                        answered  <= 1'b1;
                        connected <= 1'b1;
                        idle_cnt  <= 25'd0;
                    end
                end
            end
        end else begin
            if (idle_cnt >= WATCHDOG) begin
                buttons    <= 16'd0;
                stick_dir  <= 4'd0;
                connected  <= 1'b0;
                calibrated <= 1'b0;
                center_x   <= 8'd128;
                center_y   <= 8'd128;
            end else
                idle_cnt <= idle_cnt + 25'd1;
        end
    end
endmodule
