// SPDX-FileCopyrightText: 2026 SpiLiam
// SPDX-License-Identifier: CERN-OHL-S-2.0
// Source: https://github.com/SpiLiam/OpenCubeHDMI
// The two clocks: 50 MHz x 14.875 = 743.75 MHz, then / 5 and / 1.
// The official tool wants 700 to 1400 MHz before those divisions, and 19 MHz or more before the multiplication.
// 148.75 MHz instead of 148.5: 0.17 % fast, HDMI allows 0.5 %.
// WHOLE is the spare version, x 15 = 150 MHz: 1 % fast, out of the rule, but without a decimal part, which the official
// speed report ignores (it announces 140 MHz). Another project shows a 1080p picture on this board with 150 MHz.
module pll (input wire clk_50m, output wire clk, clk_x5, locked);
    PLLA #(
        .FCLKIN("50"), .IDIV_SEL(1), .FBDIV_SEL(1),
`ifdef WHOLE
        .MDIV_SEL(15), .MDIV_FRAC_SEL(0),
`else
        .MDIV_SEL(14), .MDIV_FRAC_SEL(7),
`endif
        .ODIV0_SEL(5), .ODIV1_SEL(1), .CLKOUT0_EN("TRUE"), .CLKOUT1_EN("TRUE"), .CLKFB_SEL("INTERNAL")
    ) plla (
        .CLKIN(clk_50m), .CLKFB(1'b0), .RESET(1'b0), .PLLPWD(1'b0), .RESET_I(1'b0), .RESET_O(1'b0),
        .PSSEL(3'b0), .PSDIR(1'b0), .PSPULSE(1'b0), .SSCPOL(1'b0), .SSCON(1'b0), .SSCMDSEL(7'b0), .SSCMDSEL_FRAC(3'b0),
        .MDCLK(1'b0), .MDOPC(2'b0), .MDAINC(1'b0), .MDWDI(8'b0),
        .LOCK(locked), .CLKOUT0(clk), .CLKOUT1(clk_x5)
    );
endmodule
