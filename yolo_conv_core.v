`timescale 1ns / 1ps

module yolo_conv_core #(
    parameter IFM_WIDTH      = 256,
    parameter IFM_HEIGHT     = 256,
    parameter IFM_CHANNEL    = 3,
    parameter OUT_CHANNEL    = 16,
    parameter FX             = 3,
    parameter FY             = 3,
    parameter WGT_DATA_SIZE  = FX*FY*IFM_CHANNEL*OUT_CHANNEL,
    parameter WGT_FILE       = "C:/yolohw/sim/inout_data_sw/log_param/CONV00_param_weight.hex",
    parameter OUT_ADDR_W     = 16
)(
    input                  clk,
    input                  rstn,
    input                  start,
    input      [1:0]       out_group,
    input                  in_vld,
    input      [31:0]      in_data,
    output reg             out_vld,
    output reg [OUT_ADDR_W-1:0] out_addr,
    output reg [31:0]      out_data,
    output reg             done
);

localparam COL_W       = $clog2(IFM_WIDTH);
localparam ROW_W       = $clog2(IFM_HEIGHT);
localparam MAC_LATENCY = 10;

(* ram_style = "distributed" *) reg [31:0] line0 [0:IFM_WIDTH-1];
(* ram_style = "distributed" *) reg [31:0] line1 [0:IFM_WIDTH-1];

reg [COL_W-1:0] col;
reg [ROW_W-1:0] row;

reg [31:0] r0_c0, r0_c1, r0_c2;
reg [31:0] r1_c0, r1_c1, r1_c2;
reg [31:0] r2_c0, r2_c1, r2_c2;

wire [31:0] line0_pix = line0[col];
wire [31:0] line1_pix = line1[col];

wire [31:0] r0_n0 = (col < 2) ? 32'd0 : r0_c1;
wire [31:0] r0_n1 = (col < 1) ? 32'd0 : r0_c2;
wire [31:0] r0_n2 = (row < 2) ? 32'd0 : line0_pix;

wire [31:0] r1_n0 = (col < 2) ? 32'd0 : r1_c1;
wire [31:0] r1_n1 = (col < 1) ? 32'd0 : r1_c2;
wire [31:0] r1_n2 = (row < 1) ? 32'd0 : line1_pix;

wire [31:0] r2_n0 = (col < 2) ? 32'd0 : r2_c1;
wire [31:0] r2_n1 = (col < 1) ? 32'd0 : r2_c2;
wire [31:0] r2_n2 = in_data;

// The streaming path can compute centers after their bottom-right pixel
// arrives. Top/left padding is handled here; bottom/right padding would need
// one extra zero row/column or an input skid buffer to avoid dropping AXI data.
wire mac_in_vld = in_vld && (row >= 1) && (col >= 1);
wire last_pixel = in_vld && (row == IFM_HEIGHT-1) && (col == IFM_WIDTH-1);
wire [OUT_ADDR_W-1:0] center_addr = ((row - 1) * IFM_WIDTH) + (col - 1);

(* rom_style = "distributed" *) reg [31:0] filter_mem [0:WGT_DATA_SIZE-1];
integer init_i;
initial begin
    for (init_i = 0; init_i < WGT_DATA_SIZE; init_i = init_i + 1)
        filter_mem[init_i] = 32'd0;
    $readmemh(WGT_FILE, filter_mem);
end

reg [287:0] selected_win0;
reg [287:0] selected_win1;
reg [287:0] selected_win2;
reg [287:0] selected_win3;
reg [287:0] mac_win0;
reg [287:0] mac_win1;
reg [287:0] mac_win2;
reg [287:0] mac_win3;
reg [383:0] mac_din;

integer oc;
integer ic;
integer tap;
integer abs_oc;
integer filter_idx;

always @(*) begin
    selected_win0 = 288'd0;
    selected_win1 = 288'd0;
    selected_win2 = 288'd0;
    selected_win3 = 288'd0;

    for (oc = 0; oc < 4; oc = oc + 1) begin
        abs_oc = out_group * 4 + oc;
        for (ic = 0; ic < 4; ic = ic + 1) begin
            for (tap = 0; tap < 9; tap = tap + 1) begin
                if ((ic < IFM_CHANNEL) && (abs_oc < OUT_CHANNEL)) begin
                    filter_idx = abs_oc * FX * FY * IFM_CHANNEL + ic * FX * FY + tap;
                    case (oc)
                        0: selected_win0[(ic*9 + tap)*8 +: 8] = filter_mem[filter_idx][7:0];
                        1: selected_win1[(ic*9 + tap)*8 +: 8] = filter_mem[filter_idx][7:0];
                        2: selected_win2[(ic*9 + tap)*8 +: 8] = filter_mem[filter_idx][7:0];
                        3: selected_win3[(ic*9 + tap)*8 +: 8] = filter_mem[filter_idx][7:0];
                    endcase
                end
            end
        end
    end
end

always @(*) begin
    mac_din = 384'd0;
    for (ic = 0; ic < 4; ic = ic + 1) begin
        mac_din[ic*96 +  0 +: 8] = r0_n0[ic*8 +: 8];
        mac_din[ic*96 +  8 +: 8] = r0_n1[ic*8 +: 8];
        mac_din[ic*96 + 16 +: 8] = r0_n2[ic*8 +: 8];
        mac_din[ic*96 + 24 +: 8] = r1_n0[ic*8 +: 8];
        mac_din[ic*96 + 32 +: 8] = r1_n1[ic*8 +: 8];
        mac_din[ic*96 + 40 +: 8] = r1_n2[ic*8 +: 8];
        mac_din[ic*96 + 48 +: 8] = r2_n0[ic*8 +: 8];
        mac_din[ic*96 + 56 +: 8] = r2_n1[ic*8 +: 8];
        mac_din[ic*96 + 64 +: 8] = r2_n2[ic*8 +: 8];
    end
end

wire [21:0] acc_o1_0;
wire [21:0] acc_o1_1;
wire [21:0] acc_o1_2;
wire [21:0] acc_o1_3;
wire [21:0] acc_o2_0;
wire [21:0] acc_o2_1;
wire [21:0] acc_o2_2;
wire [21:0] acc_o2_3;
wire        mac_vld0;
wire        mac_vld1;
wire        mac_vld2;
wire        mac_vld3;

mac_334_2 u_mac_00 (
    .clk(clk), .rstn(rstn), .vld_i(mac_in_vld),
    .win(mac_win0), .din(mac_din),
    .acc_o1(acc_o1_0), .acc_o2(acc_o2_0), .vld_o(mac_vld0)
);

mac_334_2 u_mac_01 (
    .clk(clk), .rstn(rstn), .vld_i(mac_in_vld),
    .win(mac_win1), .din(mac_din),
    .acc_o1(acc_o1_1), .acc_o2(acc_o2_1), .vld_o(mac_vld1)
);

mac_334_2 u_mac_02 (
    .clk(clk), .rstn(rstn), .vld_i(mac_in_vld),
    .win(mac_win2), .din(mac_din),
    .acc_o1(acc_o1_2), .acc_o2(acc_o2_2), .vld_o(mac_vld2)
);

mac_334_2 u_mac_03 (
    .clk(clk), .rstn(rstn), .vld_i(mac_in_vld),
    .win(mac_win3), .din(mac_din),
    .acc_o1(acc_o1_3), .acc_o2(acc_o2_3), .vld_o(mac_vld3)
);

function [7:0] relu_quant;
    input signed [21:0] acc;
    reg signed [31:0] acc32;
    reg [31:0] shifted;
    begin
        acc32 = acc;
        if (acc32 <= 0) begin
            relu_quant = 8'd0;
        end
        else begin
            shifted = acc32[31:7];
            if (shifted > 32'd255)
                relu_quant = 8'hff;
            else
                relu_quant = acc32[14:7];
        end
    end
endfunction

reg [OUT_ADDR_W-1:0] addr_pipe [0:MAC_LATENCY-1];
reg                  vld_pipe  [0:MAC_LATENCY-1];
reg [4:0]            drain_cnt;
reg                  draining;
integer p;

always @(posedge clk or negedge rstn) begin
    if (!rstn) begin
        col <= 0;
        row <= 0;
        r0_c0 <= 0; r0_c1 <= 0; r0_c2 <= 0;
        r1_c0 <= 0; r1_c1 <= 0; r1_c2 <= 0;
        r2_c0 <= 0; r2_c1 <= 0; r2_c2 <= 0;
        mac_win0 <= 0;
        mac_win1 <= 0;
        mac_win2 <= 0;
        mac_win3 <= 0;
        out_vld <= 0;
        out_addr <= 0;
        out_data <= 0;
        done <= 0;
        drain_cnt <= 0;
        draining <= 0;
        for (p = 0; p < MAC_LATENCY; p = p + 1) begin
            addr_pipe[p] <= 0;
            vld_pipe[p] <= 0;
        end
    end
    else begin
        out_vld <= 1'b0;
        done <= 1'b0;

        if (start) begin
            col <= 0;
            row <= 0;
            r0_c0 <= 0; r0_c1 <= 0; r0_c2 <= 0;
            r1_c0 <= 0; r1_c1 <= 0; r1_c2 <= 0;
            r2_c0 <= 0; r2_c1 <= 0; r2_c2 <= 0;
            mac_win0 <= selected_win0;
            mac_win1 <= selected_win1;
            mac_win2 <= selected_win2;
            mac_win3 <= selected_win3;
            drain_cnt <= 0;
            draining <= 1'b0;
            for (p = 0; p < MAC_LATENCY; p = p + 1) begin
                addr_pipe[p] <= 0;
                vld_pipe[p] <= 0;
            end
        end
        else begin
            addr_pipe[0] <= center_addr;
            vld_pipe[0] <= mac_in_vld;
            for (p = 1; p < MAC_LATENCY; p = p + 1) begin
                addr_pipe[p] <= addr_pipe[p-1];
                vld_pipe[p] <= vld_pipe[p-1];
            end

            if (in_vld) begin
                line0[col] <= line1_pix;
                line1[col] <= in_data;

                r0_c0 <= r0_n0;
                r0_c1 <= r0_n1;
                r0_c2 <= r0_n2;
                r1_c0 <= r1_n0;
                r1_c1 <= r1_n1;
                r1_c2 <= r1_n2;
                r2_c0 <= r2_n0;
                r2_c1 <= r2_n1;
                r2_c2 <= r2_n2;

                if (col == IFM_WIDTH-1) begin
                    col <= 0;
                    if (row == IFM_HEIGHT-1)
                        row <= 0;
                    else
                        row <= row + 1'b1;
                end
                else begin
                    col <= col + 1'b1;
                end
            end

            if (vld_pipe[MAC_LATENCY-1] && mac_vld0) begin
                out_vld  <= 1'b1;
                out_addr <= addr_pipe[MAC_LATENCY-1];
                out_data <= {
                    relu_quant(acc_o1_3),
                    relu_quant(acc_o1_2),
                    relu_quant(acc_o1_1),
                    relu_quant(acc_o1_0)
                };
            end

            if (last_pixel) begin
                draining <= 1'b1;
                drain_cnt <= MAC_LATENCY + 2;
            end
            else if (draining) begin
                if (drain_cnt == 0) begin
                    draining <= 1'b0;
                    done <= 1'b1;
                end
                else begin
                    drain_cnt <= drain_cnt - 1'b1;
                end
            end
        end
    end
end

endmodule
