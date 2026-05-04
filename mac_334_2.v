`timescale 1ns / 1ps

module mac_334_2(
    input         clk,
    input         rstn,
    input         vld_i,
    input [287:0] win,
    input [383:0] din,
    output[ 21:0] acc_o1,
    output[ 21:0] acc_o2,
    output        vld_o
);

// 3x3 kernel across four packed input channels. The input window is
// organized as four 4x3 channel windows, so acc_o1 and acc_o2 can reuse
// the same weights for two vertically adjacent 3x3 windows.
reg vld_i_d0, vld_i_d1, vld_i_d2, vld_i_d3;

wire [15:0] y  [0:35];
wire [15:0] yy [0:35];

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
                .x2 (din[(phys_idx+3)*8+7 : (phys_idx+3)*8]),
                .y1 (y[log_idx]),
                .y2 (yy[log_idx])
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
    .acc_o (acc_o1),
    .vld_o (vld_o)
);

adder_tree36 u_adder_tree_yy (
    .clk   (clk),
    .rstn  (rstn),
    .vld_i (vld_i_d3),
    .mul_00(yy[0]),  .mul_01(yy[1]),  .mul_02(yy[2]),  .mul_03(yy[3]),
    .mul_04(yy[4]),  .mul_05(yy[5]),  .mul_06(yy[6]),  .mul_07(yy[7]),
    .mul_08(yy[8]),  .mul_09(yy[9]),  .mul_10(yy[10]), .mul_11(yy[11]),
    .mul_12(yy[12]), .mul_13(yy[13]), .mul_14(yy[14]), .mul_15(yy[15]),
    .mul_16(yy[16]), .mul_17(yy[17]), .mul_18(yy[18]), .mul_19(yy[19]),
    .mul_20(yy[20]), .mul_21(yy[21]), .mul_22(yy[22]), .mul_23(yy[23]),
    .mul_24(yy[24]), .mul_25(yy[25]), .mul_26(yy[26]), .mul_27(yy[27]),
    .mul_28(yy[28]), .mul_29(yy[29]), .mul_30(yy[30]), .mul_31(yy[31]),
    .mul_32(yy[32]), .mul_33(yy[33]), .mul_34(yy[34]), .mul_35(yy[35]),
    .acc_o (acc_o2),
    .vld_o ()
);

endmodule
