// SPDX-FileCopyrightText: 2026 SpiLiam
// SPDX-License-Identifier: CERN-OHL-S-2.0
// Source: https://github.com/SpiLiam/OpenCubeHDMI
// 16-row x 720-pixel x 16-bit half-buffer (even OR odd console rows) mapped directly into
// 12 explicit 1024x16 SDPB banks (24 BSRAMs total for both halves, avoiding GW5A PNR30's
// automatic 32->2x16 SDPB splitting and replacing 32 width-cascaded 16Kx1 blocks).
// Input registers (one-hot ceb_r + 3-group replicated rd_off_r) eliminate fabric logic before
// BSRAM CEB/ADB; READ_MODE=1 enables OREG; registered 4:1->3:1 output mux keeps Fmax >240 MHz.
module line_buf (
    input  wire        wr_clk,
    input  wire        wr_en,
    input  wire [3:0]  wr_row,          // 4-bit bank row index (write_row[4:1])
    input  wire [9:0]  wr_col,          // 0..719
    input  wire [15:0] wr_data,

    input  wire        rd_clk,
    input  wire        rd_en,
    input  wire [3:0]  rd_bank,         // 0..11
    input  wire [9:0]  rd_off,          // 0..1023
    output wire [15:0] rd_data
);
    // 16-entry LUT: row * 720 (range 0..10800; fits in 14 bits = {bank[3:0], offset[9:0]})
    function [13:0] row_base(input [3:0] r);
        case (r)
            4'd0:    row_base = 14'd0;
            4'd1:    row_base = 14'd720;
            4'd2:    row_base = 14'd1440;
            4'd3:    row_base = 14'd2160;
            4'd4:    row_base = 14'd2880;
            4'd5:    row_base = 14'd3600;
            4'd6:    row_base = 14'd4320;
            4'd7:    row_base = 14'd5040;
            4'd8:    row_base = 14'd5760;
            4'd9:    row_base = 14'd6480;
            4'd10:   row_base = 14'd7200;
            4'd11:   row_base = 14'd7920;
            4'd12:   row_base = 14'd8640;
            4'd13:   row_base = 14'd9360;
            4'd14:   row_base = 14'd10080;
            default: row_base = 14'd10800;
        endcase
    endfunction

    wire [13:0] wr_addr = row_base(wr_row) + {4'd0, wr_col};
    wire [3:0]  wr_bank = wr_addr[13:10];
    wire [9:0]  wr_off  = wr_addr[9:0];

    // Registered one-hot CEB & 3-group replicated read address (0 LUT levels into SDPB/CEB).
    reg [11:0] ceb_r     /* synthesis syn_preserve = 1 */;
    reg [11:0] ceb_r_d1  /* synthesis syn_preserve = 1 */;
    reg [9:0]  rd_off_r0 /* synthesis syn_preserve = 1 */;
    reg [9:0]  rd_off_r1 /* synthesis syn_preserve = 1 */;
    reg [9:0]  rd_off_r2 /* synthesis syn_preserve = 1 */;
    reg [3:0]  rd_bank_d0, rd_bank_d1, rd_bank_d2;
    always @(posedge rd_clk) begin
        ceb_r     <= rd_en ? (12'd1 << rd_bank) : 12'd0;
        ceb_r_d1  <= ceb_r;
        rd_off_r0 <= rd_off;
        rd_off_r1 <= rd_off;
        rd_off_r2 <= rd_off;
        if (rd_en) rd_bank_d0 <= rd_bank;
        rd_bank_d1 <= rd_bank_d0;
        rd_bank_d2 <= rd_bank_d1;
    end

    wire [15:0] bank_do [0:11];
    genvar b;
    generate
        for (b = 0; b < 12; b = b + 1) begin : bank
            wire cea_b = wr_en && (wr_bank == b[3:0]);
            wire [9:0] rd_off_b = (b < 4) ? rd_off_r0 : (b < 8) ? rd_off_r1 : rd_off_r2;
`ifdef VERILATOR
            reg [15:0] mem [0:1023];
            reg [15:0] dout_s1, dout_s2;
            always @(posedge wr_clk) if (cea_b) mem[wr_off] <= wr_data;
            always @(posedge rd_clk) begin
                if (ceb_r[b])    dout_s1 <= mem[rd_off_b];
                if (ceb_r_d1[b]) dout_s2 <= dout_s1;
            end
            assign bank_do[b] = dout_s2;
`elsif __ICARUS__
            reg [15:0] mem [0:1023];
            reg [15:0] dout_s1, dout_s2;
            always @(posedge wr_clk) if (cea_b) mem[wr_off] <= wr_data;
            always @(posedge rd_clk) begin
                if (ceb_r[b])    dout_s1 <= mem[rd_off_b];
                if (ceb_r_d1[b]) dout_s2 <= dout_s1;
            end
            assign bank_do[b] = dout_s2;
`else
            wire [31:0] do_full;
            // For BIT_WIDTH_0=16, ADA[1:0] are byte enables (2'b11 enables both bytes).
            SDPB #(
                .READ_MODE(1'b1),
                .BIT_WIDTH_0(16),
                .BIT_WIDTH_1(16),
                .BLK_SEL_0(3'b000),
                .BLK_SEL_1(3'b000),
                .RESET_MODE("SYNC")
            ) mem (
                .DO(do_full),
                .DI({16'd0, wr_data}),
                .BLKSELA(3'b000),
                .BLKSELB(3'b000),
                .ADA({wr_off, 4'b0011}),
                .ADB({rd_off_b, 4'b0000}),
                .CLKA(wr_clk),
                .CLKB(rd_clk),
                .CEA(cea_b),
                .CEB(ceb_r[b]),
                .OCE(ceb_r_d1[b]),
                .RESET(1'b0)
            );
            assign bank_do[b] = do_full[15:0];
`endif
        end
    endgenerate

    reg [15:0] grp0, grp1, grp2;
    reg [1:0]  rd_grp_d3;
    always @(posedge rd_clk) begin
        case (rd_bank_d2[1:0])
            2'd0:    begin grp0 <= bank_do[0]; grp1 <= bank_do[4]; grp2 <= bank_do[8];  end
            2'd1:    begin grp0 <= bank_do[1]; grp1 <= bank_do[5]; grp2 <= bank_do[9];  end
            2'd2:    begin grp0 <= bank_do[2]; grp1 <= bank_do[6]; grp2 <= bank_do[10]; end
            default: begin grp0 <= bank_do[3]; grp1 <= bank_do[7]; grp2 <= bank_do[11]; end
        endcase
        rd_grp_d3 <= rd_bank_d2[3:2];
    end
    assign rd_data = (rd_grp_d3 == 2'd0) ? grp0 : (rd_grp_d3 == 2'd1) ? grp1 : grp2;
endmodule
