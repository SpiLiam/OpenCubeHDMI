// SPDX-FileCopyrightText: 2026 SpiLiam
// SPDX-License-Identifier: CERN-OHL-S-2.0
// Source: https://github.com/SpiLiam/OpenCubeHDMI
// Lightweight 115200 8N1 UART telemetry & control bridge in clk54 (~180 LUTs, 0 BSRAM, 0 DSP).
// Protocol:
//   '?'          -> OK R<r> W<w> E<e> S<s> M<m> D<d> T<t> B<b> C<c> Z<z> H<h> P<p> A<a> G<g> I<i> F<f> V<v> L<S><P><A><32> U<L><R><C>\r\n
//   <letter><0-9> -> updates menu setting (r,w,e,k,m,d,v,b,c,z,h,p,a,g,i,f), replies OK\r\n
//   's'          -> save to Flash, replies SAVED\r\n
//   'X'          -> factory reset, replies RESET\r\n
module uart_bridge #(
    parameter BAUD_DIV = 469            // 54_000_000 / 115_200 = 468.75
) (
    input  wire       clk54,
    input  wire       reset,
    input  wire       rx,
    output reg        tx,
    // Current config & telemetry snapshot (clk54)
    input  wire [1:0] res,
    input  wire       wide,
    input  wire [1:0] edge_mode,
    input  wire [1:0] scan_mode,
    input  wire [2:0] mask_mode,
    input  wire       deint_ela,
    input  wire       tv_range,
    input  wire       bt709,
    input  wire [2:0] color_prof,
    input  wire [2:0] zoom_mode,
    input  wire [1:0] hdmi_mode,
    input  wire [2:0] test_pat,
    input  wire [1:0] aud_route,
    input  wire [2:0] aud_gain,
    input  wire       i2s_delay,
    input  wire       auto_prof,
    input  wire [2:0] preset,
    input  wire [2:0] mode_code,
    input  wire       shown_54,
    input  wire       pad_seen,
    input  wire       aud_act_54,
    input  wire       aud_32k_54,
    input  wire [2:0] vu_l_54,
    input  wire [2:0] vu_r_54,
    input  wire       vu_clip_54,
    // Parsed command pulse to menu
    output reg        cmd_stb,
    output reg  [7:0] cmd_id,
    output reg  [3:0] cmd_val
);
    // ---------------- RX (2-FF sync + oversampling center check)
    reg [1:0]  rx_s;
    reg [9:0]  rx_cnt;
    reg [3:0]  rx_bit;
    reg        rx_busy;
    reg [7:0]  rx_sh, rx_byte;
    reg        rx_valid;
    always @(posedge clk54) begin
        rx_s     <= {rx_s[0], rx};
        rx_valid <= 1'b0;
        if (reset) begin
            rx_busy <= 1'b0; rx_cnt <= 10'd0; rx_bit <= 4'd0; rx_sh <= 8'd0; rx_byte <= 8'd0;
        end else if (!rx_busy) begin
            if (!rx_s[1]) begin
                rx_busy <= 1'b1;
                rx_cnt  <= BAUD_DIV / 2;
                rx_bit  <= 4'd0;
            end
        end else if (rx_cnt != 10'd0) begin
            rx_cnt <= rx_cnt - 10'd1;
        end else begin
            rx_cnt <= BAUD_DIV - 1;
            if (rx_bit == 4'd0) begin
                if (rx_s[1]) rx_busy <= 1'b0; // false start glitch
                else rx_bit <= 4'd1;
            end else if (rx_bit <= 4'd8) begin
                rx_sh  <= {rx_s[1], rx_sh[7:1]};
                rx_bit <= rx_bit + 4'd1;
            end else begin
                rx_busy <= 1'b0;
                if (rx_s[1]) begin
                    rx_byte  <= rx_sh;
                    rx_valid <= 1'b1;
                end
            end
        end
    end

    // ---------------- TX shifter
    reg [9:0]  tx_cnt;
    reg [3:0]  tx_bit;
    reg [8:0]  tx_sh;
    reg        tx_busy;
    reg        tx_start;
    reg [7:0]  tx_data;
    always @(posedge clk54) begin
        if (reset) begin
            tx <= 1'b1; tx_busy <= 1'b0; tx_cnt <= 10'd0; tx_bit <= 4'd0; tx_sh <= 9'h1FF;
        end else if (!tx_busy) begin
            tx <= 1'b1;
            if (tx_start) begin
                tx_busy <= 1'b1;
                tx_sh   <= {tx_data, 1'b0}; // start=0, LSB first
                tx_bit  <= 4'd0;
                tx_cnt  <= BAUD_DIV - 1;
                tx      <= 1'b0;
            end
        end else if (tx_cnt != 10'd0) begin
            tx_cnt <= tx_cnt - 10'd1;
        end else begin
            tx_cnt <= BAUD_DIV - 1;
            if (tx_bit == 4'd8) begin
                tx     <= 1'b1; // stop bit
                tx_bit <= 4'd9;
            end else if (tx_bit == 4'd9) begin
                tx_busy <= 1'b0;
                tx      <= 1'b1;
            end else begin
                tx_sh  <= {1'b1, tx_sh[8:1]};
                tx     <= tx_sh[1];
                tx_bit <= tx_bit + 4'd1;
            end
        end
    end

    // ---------------- Command parser & response sender
    // Response modes: 0=idle, 1=status(66B), 2=OK(4B), 3=SAVED(7B), 4=RESET(7B), 5=ERR(5B)
    reg [2:0]  resp_mode;
    reg [6:0]  resp_idx;
    reg        cmd_pending;
    reg [7:0]  pending_id;

    function [7:0] dig(input [3:0] v);
        dig = 8'h30 + {4'd0, v};
    endfunction

    function [7:0] status_char(input [6:0] idx);
        case (idx)
            7'd0:  status_char = "O"; 7'd1:  status_char = "K"; 7'd2:  status_char = " ";
            7'd3:  status_char = "R"; 7'd4:  status_char = dig({2'd0, res});        7'd5:  status_char = " ";
            7'd6:  status_char = "W"; 7'd7:  status_char = dig({3'd0, wide});       7'd8:  status_char = " ";
            7'd9:  status_char = "E"; 7'd10: status_char = dig({2'd0, edge_mode});  7'd11: status_char = " ";
            7'd12: status_char = "S"; 7'd13: status_char = dig({2'd0, scan_mode});  7'd14: status_char = " ";
            7'd15: status_char = "M"; 7'd16: status_char = dig({1'd0, mask_mode});  7'd17: status_char = " ";
            7'd18: status_char = "D"; 7'd19: status_char = dig({3'd0, deint_ela});  7'd20: status_char = " ";
            7'd21: status_char = "T"; 7'd22: status_char = dig({3'd0, tv_range});   7'd23: status_char = " ";
            7'd24: status_char = "B"; 7'd25: status_char = dig({3'd0, bt709});      7'd26: status_char = " ";
            7'd27: status_char = "C"; 7'd28: status_char = dig({1'd0, color_prof}); 7'd29: status_char = " ";
            7'd30: status_char = "Z"; 7'd31: status_char = dig({1'd0, zoom_mode});  7'd32: status_char = " ";
            7'd33: status_char = "H"; 7'd34: status_char = dig({2'd0, hdmi_mode});  7'd35: status_char = " ";
            7'd36: status_char = "P"; 7'd37: status_char = dig({1'd0, test_pat});   7'd38: status_char = " ";
            7'd39: status_char = "A"; 7'd40: status_char = dig({2'd0, aud_route});  7'd41: status_char = " ";
            7'd42: status_char = "G"; 7'd43: status_char = dig({1'd0, aud_gain});   7'd44: status_char = " ";
            7'd45: status_char = "I"; 7'd46: status_char = dig({3'd0, i2s_delay});  7'd47: status_char = " ";
            7'd48: status_char = "F"; 7'd49: status_char = dig({3'd0, auto_prof});  7'd50: status_char = " ";
            7'd51: status_char = "V"; 7'd52: status_char = dig({1'd0, mode_code});  7'd53: status_char = " ";
            7'd54: status_char = "L";
            7'd55: status_char = dig({3'd0, shown_54});
            7'd56: status_char = dig({3'd0, pad_seen});
            7'd57: status_char = dig({3'd0, aud_act_54});
            7'd58: status_char = dig({3'd0, aud_32k_54});
            7'd59: status_char = " ";
            7'd60: status_char = "U";
            7'd61: status_char = dig({1'd0, vu_l_54});
            7'd62: status_char = dig({1'd0, vu_r_54});
            7'd63: status_char = dig({3'd0, vu_clip_54});
            7'd64: status_char = " ";
            7'd65: status_char = "Q";
            7'd66: status_char = dig({1'd0, preset});
            7'd67: status_char = 8'h0D;
            7'd68: status_char = 8'h0A;
            default: status_char = 8'h20;
        endcase
    endfunction

    function is_setter(input [7:0] c);
        is_setter = (c == "r") || (c == "w") || (c == "e") || (c == "k") ||
                    (c == "m") || (c == "d") || (c == "v") || (c == "b") ||
                    (c == "c") || (c == "z") || (c == "h") || (c == "p") ||
                    (c == "a") || (c == "g") || (c == "i") || (c == "f") || (c == "q");
    endfunction

    reg [6:0] resp_len;
    reg [7:0] resp_ch;
    always @(*) begin
        resp_len = 7'd0;
        resp_ch  = 8'h20;
        case (resp_mode)
            3'd1: begin resp_len = 7'd69; resp_ch = status_char(resp_idx); end
            3'd2: begin
                resp_len = 7'd4;
                case (resp_idx) 7'd0: resp_ch = "O"; 7'd1: resp_ch = "K"; 7'd2: resp_ch = 8'h0D; default: resp_ch = 8'h0A; endcase
            end
            3'd3: begin
                resp_len = 7'd7;
                case (resp_idx)
                    7'd0: resp_ch = "S"; 7'd1: resp_ch = "A"; 7'd2: resp_ch = "V"; 7'd3: resp_ch = "E";
                    7'd4: resp_ch = "D"; 7'd5: resp_ch = 8'h0D; default: resp_ch = 8'h0A;
                endcase
            end
            3'd4: begin
                resp_len = 7'd7;
                case (resp_idx)
                    7'd0: resp_ch = "R"; 7'd1: resp_ch = "E"; 7'd2: resp_ch = "S"; 7'd3: resp_ch = "E";
                    7'd4: resp_ch = "T"; 7'd5: resp_ch = 8'h0D; default: resp_ch = 8'h0A;
                endcase
            end
            3'd5: begin
                resp_len = 7'd5;
                case (resp_idx)
                    7'd0: resp_ch = "E"; 7'd1: resp_ch = "R"; 7'd2: resp_ch = "R"; 7'd3: resp_ch = 8'h0D; default: resp_ch = 8'h0A;
                endcase
            end
            default: ;
        endcase
    end

    always @(posedge clk54) begin
        cmd_stb  <= 1'b0;
        tx_start <= 1'b0;
        if (reset) begin
            resp_mode   <= 3'd0;
            resp_idx    <= 7'd0;
            cmd_pending <= 1'b0;
            pending_id  <= 8'd0;
            cmd_id      <= 8'd0;
            cmd_val     <= 4'd0;
            tx_data     <= 8'd0;
        end else begin
            if (resp_mode != 3'd0 && !tx_busy && !tx_start) begin
                tx_data  <= resp_ch;
                tx_start <= 1'b1;
                if (resp_idx + 7'd1 >= resp_len) begin
                    resp_mode <= 3'd0;
                    resp_idx  <= 7'd0;
                end else
                    resp_idx <= resp_idx + 7'd1;
            end
            if (rx_valid) begin
                if (cmd_pending) begin
                    cmd_pending <= 1'b0;
                    if (rx_byte >= "0" && rx_byte <= "9") begin
                        cmd_stb   <= 1'b1;
                        cmd_id    <= pending_id;
                        cmd_val   <= rx_byte[3:0];
                        resp_mode <= 3'd2;
                        resp_idx  <= 7'd0;
                    end else begin
                        resp_mode <= 3'd5;
                        resp_idx  <= 7'd0;
                    end
                end else if (rx_byte == 8'h0D || rx_byte == 8'h0A || rx_byte == " ") begin
                    // ignore whitespace
                end else if (rx_byte == "?") begin
                    resp_mode <= 3'd1;
                    resp_idx  <= 7'd0;
                end else if (rx_byte == "s") begin
                    cmd_stb   <= 1'b1;
                    cmd_id    <= "s";
                    cmd_val   <= 4'd0;
                    resp_mode <= 3'd3;
                    resp_idx  <= 7'd0;
                end else if (rx_byte == "X") begin
                    cmd_stb   <= 1'b1;
                    cmd_id    <= "X";
                    cmd_val   <= 4'd0;
                    resp_mode <= 3'd4;
                    resp_idx  <= 7'd0;
                end else if (is_setter(rx_byte)) begin
                    cmd_pending <= 1'b1;
                    pending_id  <= rx_byte;
                end else begin
                    resp_mode <= 3'd5;
                    resp_idx  <= 7'd0;
                end
            end
        end
    end
endmodule
