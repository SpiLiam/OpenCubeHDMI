// SPDX-FileCopyrightText: 2026 SpiLiam
// SPDX-License-Identifier: CERN-OHL-S-2.0
// Source: https://github.com/SpiLiam/OpenCubeHDMI
// Generates exact 54.000 MHz (0 ppm) from Tang Primer 25K Dock's 50 MHz XO (pin E2) for zero-wire self-test:
//   50 MHz / 1 * 27 / 25 = 54.000 MHz (Fvco = 1350 MHz)
module pll_self (
    input  wire clk50,
    output wire clk54,
    output wire locked
);
    PLLA #(
        .FCLKIN("50"), .IDIV_SEL(1), .FBDIV_SEL(1), .MDIV_SEL(27), .MDIV_FRAC_SEL(0),
        .ODIV0_SEL(25), .ODIV0_FRAC_SEL(0), .CLKOUT0_EN("TRUE"), .CLKFB_SEL("INTERNAL")
    ) p54 (
        .CLKIN(clk50), .RESET(1'b0),
        .CLKFB(1'b0), .PLLPWD(1'b0), .RESET_I(1'b0), .RESET_O(1'b0),
        .PSSEL(3'b0), .PSDIR(1'b0), .PSPULSE(1'b0), .SSCPOL(1'b0), .SSCON(1'b0), .SSCMDSEL(7'b0), .SSCMDSEL_FRAC(3'b0),
        .MDCLK(1'b0), .MDOPC(2'b0), .MDAINC(1'b0), .MDWDI(8'b0),
        .LOCK(locked), .CLKOUT0(clk54)
    );
endmodule
