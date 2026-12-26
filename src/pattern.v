// SPDX-FileCopyrightText: 2026 SpiLiam
// SPDX-License-Identifier: CERN-OHL-S-2.0
// Source: https://github.com/SpiLiam/OpenCubeHDMI
// Test picture and test sound: eight colour bars, a grey ramp, one-pixel stripes,
// a one-pixel white border, a square that slides, and a box that lights up on the
// side where the beep is heard.
module pattern (
    input  wire        clk,
    input  wire        reset,
    input  wire [11:0] x,
    input  wire [10:0] y,
    output reg  [23:0] rgb,             // 4 clocks after x and y
    output reg         sample_strobe,
    output reg  [15:0] left,
    output reg  [15:0] right
);
    parameter [17:0] CTS = 18'd148750;  // 48 samples every CTS clocks: see hdmi_tx

    // ---------------------------------------------------------------- once a picture
    reg [10:0] slide;                   // the square moves 8 pixels a picture: skipped pictures show
    reg [6:0]  beat;                    // 128 pictures: left, silence, right, silence
    reg        new_picture;
    always @(posedge clk) begin
        new_picture <= x == 0 && y == 11'd1100;
        if (reset) begin
            slide <= 0; beat <= 0;
        end else if (new_picture) begin
            slide <= slide >= 11'd1784 ? 11'd0 : slide + 11'd8;
            beat  <= beat + 7'd1;
        end
    end
    wire beep_left  = beat[6:4] == 3'd0;
    wire beep_right = beat[6:4] == 3'd4;

    // ---------------------------------------------------------------- picture
    reg [2:0]  bar1;
    reg [7:0]  bar_count, ramp1;
    reg [2:0]  ramp_count;
    reg        border1, square_x1, square_y1, box_l1, box_r1, box_y1, bars1, ramp_y1, lines_v1, lines_h1, x0_1, y0_1, left_half1;
    reg [11:0] from_square;
    reg [7:0]  r2, g2, b2;
    reg        overlay2, white2;
    reg [23:0] rgb3;
    always @(posedge clk) begin
        // 1: where are we
        if (x == 0) begin
            bar1 <= 0; bar_count <= 0; ramp1 <= 0; ramp_count <= 0;
        end else begin
            if (bar_count == 8'd239) begin bar_count <= 0; bar1 <= bar1 + 3'd1; end
            else bar_count <= bar_count + 8'd1;
            if (ramp_count == 3'd6) begin ramp_count <= 0; if (ramp1 != 8'hff) ramp1 <= ramp1 + 8'd1; end
            else ramp_count <= ramp_count + 3'd1;
        end
        border1   <= x == 0 || x == 12'd1919 || y == 0 || y == 11'd1079;
        from_square <= x - {1'b0, slide};
        square_y1 <= y >= 11'd560 && y < 11'd688;
        box_l1    <= x >= 12'd64 && x < 12'd192;
        box_r1    <= x >= 12'd1728 && x < 12'd1856;
        box_y1    <= y >= 11'd240 && y < 11'd368;
        bars1     <= y < 11'd540;
        ramp_y1   <= y >= 11'd720 && y < 11'd860;
        lines_v1  <= y >= 11'd860 && y < 11'd960;
        lines_h1  <= y >= 11'd960;
        x0_1 <= x[0]; y0_1 <= y[0];
        // 2: the background
        r2 <= bars1 ? {8{!bar1[1]}} : ramp_y1 ? ramp1 : lines_v1 ? {8{x0_1}} : lines_h1 ? {8{y0_1}} : 8'h20;
        g2 <= bars1 ? {8{!bar1[2]}} : ramp_y1 ? ramp1 : lines_v1 ? {8{x0_1}} : lines_h1 ? {8{y0_1}} : 8'h20;
        b2 <= bars1 ? {8{!bar1[0]}} : ramp_y1 ? ramp1 : lines_v1 ? {8{x0_1}} : lines_h1 ? {8{y0_1}} : 8'h30;
        overlay2 <= border1 || (square_y1 && from_square[11:7] == 0) || (box_y1 && (box_l1 || box_r1));
        white2   <= border1 || (square_y1 && from_square[11:7] == 0) || (box_l1 ? beep_left : beep_right);
        // 3 and 4
        rgb3 <= overlay2 ? {24{white2}} : {r2, g2, b2};
        rgb  <= rgb3;
    end

    // ---------------------------------------------------------------- sound
    // A soft 1 kHz triangle: 48 samples a wave.
    reg [18:0] clock_sum;
    reg [5:0]  wave;
    reg [14:0] level;
    always @(posedge clk) begin
        if (reset) begin
            clock_sum <= 0; sample_strobe <= 0; wave <= 0;
        end else begin
            sample_strobe <= clock_sum >= CTS - 18'd48;
            clock_sum     <= clock_sum >= CTS - 18'd48 ? clock_sum + 19'd48 - CTS : clock_sum + 19'd48;
            if (sample_strobe) wave <= wave == 6'd47 ? 6'd0 : wave + 6'd1;
        end
        level <= {wave < 6'd24 ? wave : 6'd47 - wave, 8'd0};
        left  <= beep_left  ? {2'b00, level[13:0]} - 16'd2944 : 16'd0;
        right <= beep_right ? {2'b00, level[13:0]} - 16'd2944 : 16'd0;
    end
endmodule
