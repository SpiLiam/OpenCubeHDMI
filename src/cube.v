// SPDX-FileCopyrightText: 2026 SpiLiam
// SPDX-License-Identifier: CERN-OHL-S-2.0
// Source: https://github.com/SpiLiam/OpenCubeHDMI
// From the wires of the console to the three HDMI words. The two clocks must come from the same source, clk being
// 250/91 of clk54. The lengths below make each of our pictures last as long as one of the console's:
//   480p, 480i        2200 x 1125          exactly, and the standard for 60 Hz
//   576p, 576i        2635 x 1126 + 22.97  the standard for 50 Hz is 2640 x 1125
//   240p              2216 x 1119 + 10.29
//   288p              2652 x 1117 + 1.71
// The remainder goes one clock at a time into lines of the blanking, and is corrected when 3 clocks are missing.
module cube (
    input  wire       clk54,
    input  wire [7:0] data,
    input  wire       csel,
    input  wire       bit_clock, side, bit_in,
    input  wire       clk,
    input  wire       reset,
    input  wire       sound_on,
    input  wire       smooth,
    output wire [9:0] tmds0, tmds1, tmds2,
    output reg        shown
);
    wire        write, started, pal, fast, interlaced, lower;
    wire [4:0]  write_row;
    wire [9:0]  write_column;
    wire [15:0] write_point;
    cube_port port (clk54, data, csel, write, write_row, write_column, write_point, started,
                    pal, fast, interlaced, lower);

    wire [11:0] x;
    wire [10:0] y;
    wire [23:0] rgb;
    reg  [1:0]  kind;                   // 50 Hz; every row at once in half the lines (240p, 288p)
    reg  [11:0] h_total;
    reg  [10:0] v_total;
    reg  [4:0]  remainder, extra;
    always @(posedge clk) case (kind)
        2'b00: begin h_total <= 12'd2200; v_total <= 11'd1125; remainder <= 5'd0;  end
        2'b01: begin h_total <= 12'd2216; v_total <= 11'd1119; remainder <= 5'd10; end
        2'b10: begin h_total <= 12'd2635; v_total <= 11'd1126; remainder <= 5'd23; end
        2'b11: begin h_total <= 12'd2652; v_total <= 11'd1117; remainder <= 5'd2;  end
    endcase
    enlarge #(.PICTURE_DELAY(4)) enlarge (clk54, write, write_row, write_column, write_point,
                                          clk, shown, smooth, pal, fast, interlaced, lower, v_total, x, y, rgb);

    // Our line 0 starts one line after the first two rows are in. Once set, both pictures keep in step: moving again
    // means that the console changed something. The lower field comes half a line later: it does not count. A new mode
    // starts with the restart, two clocks after its lengths are set.
    reg        [2:0]  arrive;
    reg        [1:0]  lower_in, kind_in0, kind_in;
    reg               arrived, near, restart, seen;
    reg        [1:0]  moving;
    reg signed [12:0] ahead;            // how far we are past the start of the last line
    reg signed [12:0] past, early, error;
    reg        [11:0] h_near;
    reg        [10:0] v_last, v_before;
    reg               on_last, beside;
    reg signed [3:0]  correction;
    always @(posedge clk) begin
        arrive   <= {arrive[1:0], started};
        arrived  <= arrive[2] != arrive[1];
        lower_in <= {lower_in[0], lower};
        kind_in0 <= {pal, !fast && !interlaced};
        kind_in  <= kind_in0;
        h_near   <= h_total - 12'd7;
        v_last   <= v_total - 11'd1;
        v_before <= v_total - 11'd2;
        on_last  <= y == v_last;
        beside   <= y == v_last || y == v_before;
        past     <= $signed({1'b0, x}) + 13'sd7;
        early    <= $signed({1'b0, x}) - $signed({1'b0, h_near});
        ahead    <= on_last ? past : early;
        near     <= beside && (&ahead[12:5] || ~|ahead[12:5]);      // within 32 clocks
        error    <= ahead;
        moving   <= {moving[0], arrived && !lower_in[1] && (!near || kind != kind_in)};
        restart  <= moving[1];
        extra    <= remainder + {correction[3], correction};
        if (reset) begin
            seen <= 1'b0; shown <= 1'b0; correction <= 4'sd0; kind <= 2'b00;
        end else if (arrived) begin
            seen       <= !lower_in[1] || (shown && kind == kind_in);   // a lower field alone does not set the pace
            correction <= 4'sd0;
            if (!lower_in[1]) begin
                kind       <= kind_in;
                correction <= !near || kind != kind_in || remainder == 5'd0 ? 4'sd0
                            : error > 13'sd2 ? 4'sd2 : error < -13'sd2 ? -4'sd2 : 4'sd0;
            end
        end else if (y == 11'd1100 && x == 12'd0) begin
            shown <= seen;
            seen  <= 1'b0;
        end
    end

    wire        strobe;
    wire [15:0] left, right;
    wire [19:0] cts;
    cube_sound sound (clk, bit_clock, side, bit_in, strobe, left, right, cts);
    hdmi_tx #(.PICTURE_DELAY(4)) tx (clk, reset, h_total, v_total, extra, kind[1], restart, sound_on,
                                      x, y, rgb, cts, strobe, left, right, tmds0, tmds1, tmds2);
endmodule
