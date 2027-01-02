// SPDX-FileCopyrightText: 2026 SpiLiam
// SPDX-License-Identifier: CERN-OHL-S-2.0
// Source: https://github.com/SpiLiam/OpenCubeHDMI
// The screen's clocks, made from the console's 54 MHz so that both pictures last as long:
//   fast = 0 (720p, 1080p): 54 x 20 / 11.375 =  94.945 MHz -> / 2 x 15.625 / 5 = 148.352 MHz (x5 = 741.758 MHz)
//   fast = 1 (1440p 4:3):   54 x 24 / 11.375 = 113.934 MHz -> / 2 x 15.625 / 5 = 178.022 MHz (x5 = 890.110 MHz)
// Both ratios are exact: 54 x 250 / 91 and 54 x 300 / 91.
// A glitch-free DCS switches the ~100 MHz intermediate clock while the second PLLA is held in reset.
module pll_cube (
    input  wire clk54,
    input  wire fast,
    output wire clk,
    output wire clk_x5,
    output wire locked
);
    wire mid_1080, lock_1080;
    wire mid_1440, lock_1440;
    wire middle;
    reg  pwd_1080 = 1'b0;
    reg  pwd_1440 = 1'b1;

    PLLA #(
        .FCLKIN("54"), .IDIV_SEL(1), .FBDIV_SEL(1), .MDIV_SEL(20), .MDIV_FRAC_SEL(0),
        .ODIV0_SEL(11), .ODIV0_FRAC_SEL(3), .CLKOUT0_EN("TRUE"), .CLKFB_SEL("INTERNAL")
    ) first_1080 (
        .CLKIN(clk54), .RESET(1'b0),
        .CLKFB(1'b0), .PLLPWD(pwd_1080), .RESET_I(1'b0), .RESET_O(1'b0),
        .PSSEL(3'b0), .PSDIR(1'b0), .PSPULSE(1'b0), .SSCPOL(1'b0), .SSCON(1'b0), .SSCMDSEL(7'b0), .SSCMDSEL_FRAC(3'b0),
        .MDCLK(1'b0), .MDOPC(2'b0), .MDAINC(1'b0), .MDWDI(8'b0),
        .LOCK(lock_1080), .CLKOUT0(mid_1080)
    );

    PLLA #(
        .FCLKIN("54"), .IDIV_SEL(1), .FBDIV_SEL(1), .MDIV_SEL(24), .MDIV_FRAC_SEL(0),
        .ODIV0_SEL(11), .ODIV0_FRAC_SEL(3), .CLKOUT0_EN("TRUE"), .CLKFB_SEL("INTERNAL")
    ) first_1440 (
        .CLKIN(clk54), .RESET(1'b0),
        .CLKFB(1'b0), .PLLPWD(pwd_1440), .RESET_I(1'b0), .RESET_O(1'b0),
        .PSSEL(3'b0), .PSDIR(1'b0), .PSPULSE(1'b0), .SSCPOL(1'b0), .SSCON(1'b0), .SSCMDSEL(7'b0), .SSCMDSEL_FRAC(3'b0),
        .MDCLK(1'b0), .MDOPC(2'b0), .MDAINC(1'b0), .MDWDI(8'b0),
        .LOCK(lock_1440), .CLKOUT0(mid_1440)
    );

    // 2-FF sync async PLL lock signals into clk54; wake-before-switch FSM powers down the inactive PLLA.
    localparam ST_RUN = 2'd0, ST_WAKE = 2'd1, ST_SWITCH = 2'd2, ST_SETTLE = 2'd3;
    reg [1:0] state = ST_RUN;
    reg       fast_sel = 1'b0;
    reg [1:0] fast_sync = 2'b00;
    reg [1:0] lock1080_s = 2'b00;
    reg [1:0] lock1440_s = 2'b00;
    reg [1:0] lock2_s    = 2'b00;
    reg [4:0] switch_wait = 5'd0;
    reg [5:0] wake_cnt    = 6'd0;
    reg [19:0] settle_cnt = 20'd0;
    reg       switching   = 1'b0;
    reg       second_rst  = 1'b1;
    reg       locked_r    = 1'b0;
    wire      second_locked;
    wire      active_ok = fast_sel ? lock1440_s[1] : lock1080_s[1];
    wire      target_ok = fast_sync[1] ? lock1440_s[1] : lock1080_s[1];
    always @(posedge clk54) begin
        fast_sync  <= {fast_sync[0], fast};
        lock1080_s <= {lock1080_s[0], lock_1080};
        lock1440_s <= {lock1440_s[0], lock_1440};
        lock2_s    <= {lock2_s[0], second_locked};
        second_rst <= !active_ok || switching;
        locked_r   <= active_ok && !switching && (state == ST_RUN) && lock2_s[1];
        case (state)
            ST_RUN: begin
                switching <= 1'b0;
                wake_cnt  <= 6'd0;
                if (fast_sync[1] != fast_sel) begin
                    // Wake target stage-1 PLLA before switching DCS.
                    if (fast_sync[1]) pwd_1440 <= 1'b0;
                    else              pwd_1080 <= 1'b0;
                    state <= ST_WAKE;
                end else begin
                    // Power down the unused stage-1 PLLA once active path is locked.
                    pwd_1080 <= fast_sel;
                    pwd_1440 <= !fast_sel;
                end
            end
            ST_WAKE: begin
                // Require 64 consecutive locked clk54 cycles before switching DCS.
                if (target_ok) begin
                    if (&wake_cnt) begin
                        switching   <= 1'b1;
                        switch_wait <= 5'd0;
                        fast_sel    <= fast_sync[1];
                        wake_cnt    <= 6'd0;
                        state       <= ST_SWITCH;
                    end else
                        wake_cnt <= wake_cnt + 6'd1;
                end else
                    wake_cnt <= 6'd0;
            end
            ST_SWITCH: begin
                switching <= 1'b1;
                if (&switch_wait) begin
                    switching  <= 1'b0;
                    settle_cnt <= 20'd0;
                    state      <= ST_SETTLE;
                end else
                    switch_wait <= switch_wait + 5'd1;
            end
            default: begin
                // Wait for second PLL to re-lock before powering down the old stage-1 PLL. Not for ever: after 19 ms (6 ms at
                // most, says the maker) we go back to ST_RUN, or the menu could never return to the resolution before.
                settle_cnt <= settle_cnt + 20'd1;
                if (lock2_s[1] || &settle_cnt) begin
                    pwd_1080 <= fast_sel;
                    pwd_1440 <= !fast_sel;
                    state    <= ST_RUN;
                end
            end
        endcase
    end

    DCS #(.DCS_MODE("RISING")) mux (
        .CLKOUT(middle),
        .CLKIN0(mid_1080),
        .CLKIN1(mid_1440),
        .CLKIN2(1'b0),
        .CLKIN3(1'b0),
        .CLKSEL({2'b00, fast_sel, !fast_sel}),
        .SELFORCE(1'b0)
    );

    PLLA #(
        .FCLKIN("113.9341"), .IDIV_SEL(2), .FBDIV_SEL(1), .MDIV_SEL(15), .MDIV_FRAC_SEL(5),
        .ODIV0_SEL(5), .ODIV1_SEL(1), .CLKOUT0_EN("TRUE"), .CLKOUT1_EN("TRUE"), .CLKFB_SEL("INTERNAL")
    ) second (
        .CLKIN(middle), .RESET(second_rst),
        .CLKFB(1'b0), .PLLPWD(1'b0), .RESET_I(1'b0), .RESET_O(1'b0),
        .PSSEL(3'b0), .PSDIR(1'b0), .PSPULSE(1'b0), .SSCPOL(1'b0), .SSCON(1'b0), .SSCMDSEL(7'b0), .SSCMDSEL_FRAC(3'b0),
        .MDCLK(1'b0), .MDOPC(2'b0), .MDAINC(1'b0), .MDWDI(8'b0),
        .LOCK(second_locked), .CLKOUT0(clk), .CLKOUT1(clk_x5)
    );
    assign locked = locked_r;
endmodule
