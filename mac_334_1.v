`timescale 1ns / 1ps

module mac_334_1(
    input         clk,
    input         rstn,
    input         vld_i,
    input [287:0] win,
    input [383:0] din,
    output[ 21:0] acc_o,
    output        vld_o
);

reg vld_i_d0, vld_i_d1, vld_i_d2, vld_i_d3;

wire [15:0] y [0:35];
wire [15:0] unused_y2 [0:35];

genvar r, c;
generate
    for (r = 0; r < 4; r = r + 1) begin : gen_row
        for (c = 0; c < 9; c = c + 1) begin : gen_col
            localparam phys_idx = r * 12 + c;
            localparam log_idx  = r * 9 + c;

            dual_mul u_inst (
                .clk(clk),
                .w  (win[log_idx*8+7 : log_idx*8]),
                .x1 (din[phys_idx*8+7 : phys_idx*8]),
                .x2 (8'd0),
                .y1 (y[log_idx]),
                .y2 (unused_y2[log_idx])
            );
        end
    end
endgenerate

always @(posedge clk or negedge rstn) begin
    if (!rstn) begin
        vld_i_d0 <= 1'b0;
        vld_i_d1 <= 1'b0;
        vld_i_d2 <= 1'b0;
        vld_i_d3 <= 1'b0;
    end
    else begin
        vld_i_d0 <= vld_i;
        vld_i_d1 <= vld_i_d0;
        vld_i_d2 <= vld_i_d1;
        vld_i_d3 <= vld_i_d2;
    end
end

adder_tree36 u_adder_tree_y (
    .clk   (clk),
    .rstn  (rstn),
    .vld_i (vld_i_d3),
    .mul_00(y[0]),  .mul_01(y[1]),  .mul_02(y[2]),  .mul_03(y[3]),
    .mul_04(y[4]),  .mul_05(y[5]),  .mul_06(y[6]),  .mul_07(y[7]),
    .mul_08(y[8]),  .mul_09(y[9]),  .mul_10(y[10]), .mul_11(y[11]),
    .mul_12(y[12]), .mul_13(y[13]), .mul_14(y[14]), .mul_15(y[15]),
    .mul_16(y[16]), .mul_17(y[17]), .mul_18(y[18]), .mul_19(y[19]),
    .mul_20(y[20]), .mul_21(y[21]), .mul_22(y[22]), .mul_23(y[23]),
    .mul_24(y[24]), .mul_25(y[25]), .mul_26(y[26]), .mul_27(y[27]),
    .mul_28(y[28]), .mul_29(y[29]), .mul_30(y[30]), .mul_31(y[31]),
    .mul_32(y[32]), .mul_33(y[33]), .mul_34(y[34]), .mul_35(y[35]),
    .acc_o (acc_o),
    .vld_o (vld_o)
);

endmodule
