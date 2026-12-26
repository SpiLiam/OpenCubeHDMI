// SPDX-FileCopyrightText: 2026 SpiLiam
// SPDX-License-Identifier: CERN-OHL-S-2.0
// Source: https://github.com/SpiLiam/OpenCubeHDMI
// The screen's clocks, made from the console's 54 MHz so that both pictures last exactly as long:
//   54 x 25 = 1350 MHz, / 11.375 = 118.68 MHz;  / 2 x 12.5 = 741.76 MHz, / 5 = 148.352 MHz.
// That is 54 x 250 / 91, and 2200 x 1125 points at that speed last as long as 858 x 525 x 2 clocks of 54 MHz.
module pll_cube (input wire clk54, output wire clk, clk_x5, locked);
    wire middle, first_locked;
    PLLA #(
        .FCLKIN("54"), .IDIV_SEL(1), .FBDIV_SEL(1), .MDIV_SEL(25), .MDIV_FRAC_SEL(0),
        .ODIV0_SEL(11), .ODIV0_FRAC_SEL(3), .CLKOUT0_EN("TRUE"), .CLKFB_SEL("INTERNAL")
    ) first (
        .CLKIN(clk54), .RESET(1'b0),
        .CLKFB(1'b0), .PLLPWD(1'b0), .RESET_I(1'b0), .RESET_O(1'b0),
        .PSSEL(3'b0), .PSDIR(1'b0), .PSPULSE(1'b0), .SSCPOL(1'b0), .SSCON(1'b0), .SSCMDSEL(7'b0), .SSCMDSEL_FRAC(3'b0),
        .MDCLK(1'b0), .MDOPC(2'b0), .MDAINC(1'b0), .MDWDI(8'b0),
        .LOCK(first_locked), .CLKOUT0(middle)
    );
    PLLA #(
        .FCLKIN("118.6813"), .IDIV_SEL(2), .FBDIV_SEL(1), .MDIV_SEL(12), .MDIV_FRAC_SEL(4),
        .ODIV0_SEL(5), .ODIV1_SEL(1), .CLKOUT0_EN("TRUE"), .CLKOUT1_EN("TRUE"), .CLKFB_SEL("INTERNAL")
    ) second (
        .CLKIN(middle), .RESET(!first_locked),
        .CLKFB(1'b0), .PLLPWD(1'b0), .RESET_I(1'b0), .RESET_O(1'b0),
        .PSSEL(3'b0), .PSDIR(1'b0), .PSPULSE(1'b0), .SSCPOL(1'b0), .SSCON(1'b0), .SSCMDSEL(7'b0), .SSCMDSEL_FRAC(3'b0),
        .MDCLK(1'b0), .MDOPC(2'b0), .MDAINC(1'b0), .MDWDI(8'b0),
        .LOCK(locked), .CLKOUT0(clk), .CLKOUT1(clk_x5)
    );
endmodule
