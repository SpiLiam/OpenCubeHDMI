// SPDX-FileCopyrightText: 2026 SpiLiam
// SPDX-License-Identifier: CERN-OHL-S-2.0
// Source: https://github.com/SpiLiam/OpenCubeHDMI
// The console's sound: three wires, 16 bits a side, highest bit first. A side is complete at the first bit clock after
// `side` has changed; `side` is 1 during the left one. Also measures how many of our clocks 48 samples take, which is
// what the screen needs to rebuild the sound clock (CTS, for N = 6144).
module cube_sound (
    input  wire        clk,
    input  wire        bit_clock, side, bit_in,
    output reg         strobe,
    output reg  [15:0] left, right,
    output reg  [19:0] cts
);
    initial cts = 20'd148352;
    reg [2:0]  bc;
    reg [1:0]  sd, bi;
    reg        side_before;
    reg [15:0] shift, left_held;
    reg [5:0]  samples;
    reg [19:0] clocks;
    wire       tick = bc[1] && !bc[2];
    always @(posedge clk) begin
        bc <= {bc[1:0], bit_clock}; sd <= {sd[0], side}; bi <= {bi[0], bit_in};
        strobe <= 1'b0;
        if (tick) begin
            shift       <= {shift[14:0], bi[1]};
            side_before <= sd[1];
            if (side_before && !sd[1]) left_held <= shift;
            if (!side_before && sd[1]) begin
                left   <= left_held;
                right  <= shift;
                strobe <= 1'b1;
            end
        end
        clocks <= clocks + 20'd1;
        if (strobe) begin
            samples <= samples == 6'd47 ? 6'd0 : samples + 6'd1;
            if (samples == 6'd47) begin cts <= clocks; clocks <= 20'd1; end
        end
    end
endmodule
