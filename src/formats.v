// SPDX-FileCopyrightText: 2026 SpiLiam
// SPDX-License-Identifier: CERN-OHL-S-2.0
// Source: https://github.com/SpiLiam/OpenCubeHDMI
// The size of the picture and of its invisible border, for each resolution and each rate of the console. The lengths make
// each of our pictures last as long as one of the console's. The clock is 148.35 MHz, or 178.02 for 1920x1440; 1280x720
// lasts two clocks a point.
//
//               480p, 480i             240p                 576p, 576i (50 Hz)    288p (50 Hz)
//   1280x720    1650 x 750             1662 x 746 + 5.14    1978 x 750 + 16.48    1954 x 758 + 10.86
//   1920x1080   2200 x 1125            2216 x 1119 + 10.29  2635 x 1126 + 22.97   2652 x 1117 + 1.71
//   1920x1440   2000 x 1485            2016 x 1476 + 41.14  2372 x 1501 + 67.56   2351 x 1512 + 30.86
//
// The remainder goes into `lines` lines of the border, each `stretch` points longer.
module formats (
    input  wire        clk,
    input  wire [1:0]  resolution,      // 0: 1280x720, 1: 1920x1080, 2: 1920x1440 (4:3)
    input  wire [2:0]  kind,            // {short_240p, 50 Hz, slow_prog (240p/288p)}
    input  wire        wide,            // 0: 4:3, 1: 16:9 widescreen
    input  wire        bt709,           // 0: BT.601 (PB2 C=01), 1: BT.709 (PB2 C=10)
    output reg         half /* synthesis syn_preserve = 1 */,
    output reg         v_neg /* synthesis syn_preserve = 1 */,
    output reg  [11:0] h_active /* synthesis syn_preserve = 1 */,
    output reg  [11:0] h_total  /* synthesis syn_preserve = 1 */,
    output reg  [11:0] h_sync   /* synthesis syn_preserve = 1 */,
    output reg  [11:0] h_sync_end /* synthesis syn_preserve = 1 */,
    output reg  [10:0] v_active /* synthesis syn_preserve = 1 */,
    output reg  [10:0] v_total  /* synthesis syn_preserve = 1 */,
    output reg  [10:0] v_sync   /* synthesis syn_preserve = 1 */,
    output reg  [10:0] v_sync_end /* synthesis syn_preserve = 1 */,
    output reg  [4:0]  lines,
    output reg  [1:0]  stretch,
    output reg  [7:0]  shape, code      // for the screen: 16:9 or 4:3, number of the picture format
);
    reg [8:0] back;                     // from the horizontal sync to the end of the line
    reg [5:0] width;
    reg [2:0] front;
    reg [1:0] res_f /* synthesis syn_preserve = 1 */;
    reg [2:0] kind_f /* synthesis syn_preserve = 1 */;
    reg       wide_f /* synthesis syn_preserve = 1 */;
    reg       bt709_f /* synthesis syn_preserve = 1 */;
    always @(posedge clk) begin
        res_f   <= resolution;
        kind_f  <= kind;
        wide_f  <= wide;
        bt709_f <= bt709;
        case ({res_f, kind_f})
            5'b00_000: {h_total, v_total, lines, stretch} <= {12'd1650, 11'd750,  5'd0,  2'd1};
            5'b00_001: {h_total, v_total, lines, stretch} <= {12'd1662, 11'd746,  5'd5,  2'd1};
            5'b00_010: {h_total, v_total, lines, stretch} <= {12'd1978, 11'd750,  5'd8,  2'd2};
            5'b00_011: {h_total, v_total, lines, stretch} <= {12'd1954, 11'd758,  5'd11, 2'd1};
            5'b00_101: {h_total, v_total, lines, stretch} <= {12'd1649, 11'd749,  5'd14, 2'd3}; // 240p-262 (60.054 Hz)
            5'b10_000: {h_total, v_total, lines, stretch} <= {12'd2000, 11'd1485, 5'd0,  2'd1};
            5'b10_001: {h_total, v_total, lines, stretch} <= {12'd2016, 11'd1476, 5'd14, 2'd3};
            5'b10_010: {h_total, v_total, lines, stretch} <= {12'd2372, 11'd1501, 5'd23, 2'd3};
            5'b10_011: {h_total, v_total, lines, stretch} <= {12'd2351, 11'd1512, 5'd15, 2'd2};
            5'b10_101: {h_total, v_total, lines, stretch} <= {12'd2007, 11'd1477, 5'd4,  2'd1}; // 240p-262 (60.054 Hz)
            5'b01_001: {h_total, v_total, lines, stretch} <= {12'd2216, 11'd1119, 5'd10, 2'd1};
            5'b01_010: {h_total, v_total, lines, stretch} <= {12'd2635, 11'd1126, 5'd23, 2'd1};
            5'b01_011: {h_total, v_total, lines, stretch} <= {12'd2652, 11'd1117, 5'd2,  2'd1};
            5'b01_101: {h_total, v_total, lines, stretch} <= {12'd2188, 11'd1129, 5'd17, 2'd2}; // 240p-262 (60.054 Hz)
            default:   {h_total, v_total, lines, stretch} <= {12'd2200, 11'd1125, 5'd0,  2'd1};
        endcase
        case (res_f)
            2'd0:    {half, h_active, v_active, back, width, front} <= {1'b1, 12'd1280, 11'd720,  9'd260, 6'd40, 3'd5};
            2'd2:    {half, h_active, v_active, back, width, front} <= {1'b0, 12'd1920, 11'd1440, 9'd72,  6'd32, 3'd4};
            default: {half, h_active, v_active, back, width, front} <= {1'b0, 12'd1920, 11'd1080, 9'd192, 6'd44, 3'd4};
        endcase
        h_sync     <= h_total - {3'd0, back};
        h_sync_end <= h_sync + {6'd0, width};
        v_sync     <= v_active + {8'd0, front};
        v_sync_end <= v_sync + 11'd5;
        shape      <= {bt709_f ? 2'b10 : 2'b01, (res_f == 2'd2 && !wide_f) ? 6'h18 : 6'h28};
        v_neg      <= (res_f == 2'd2); // CVT-RB +H/-V polarity for 1920x1440
        code       <= res_f == 2'd2 ? 8'd0 : res_f == 2'd0 ? (kind_f[1] ? 8'd19 : 8'd4) : kind_f[1] ? 8'd31 : 8'd16;
    end
endmodule
