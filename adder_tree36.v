`timescale 1ns / 1ps

module adder_tree36(
    input clk, 
    input rstn,
    input vld_i,
    input [15:0] mul_00, mul_01, mul_02, mul_03, mul_04, mul_05, mul_06, mul_07,
    input [15:0] mul_08, mul_09, mul_10, mul_11, mul_12, mul_13, mul_14, mul_15,
    input [15:0] mul_16, mul_17, mul_18, mul_19, mul_20, mul_21, mul_22, mul_23,
    input [15:0] mul_24, mul_25, mul_26, mul_27, mul_28, mul_29, mul_30, mul_31,
    input [15:0] mul_32, mul_33, mul_34, mul_35, 

    output [21:0] acc_o, // 20 -> 22비트로 확장 (오버플로우 방지)
    output        vld_o 
);

//----------------------------------------------------------------------
// Signals - 선언부 보강
//----------------------------------------------------------------------
reg [16:0] y1_00, y1_01, y1_02, y1_03, y1_04, y1_05, y1_06, y1_07, y1_08, y1_09, y1_10, y1_11, y1_12, y1_13, y1_14, y1_15, y1_16, y1_17;
reg [17:0] y2_0, y2_1, y2_2, y2_3, y2_4, y2_5, y2_6, y2_7, y2_8;
reg [18:0] y3_0, y3_1, y3_2, y3_3, y3_4; // 5개 선언
reg [19:0] y4_0, y4_1, y4_2;           // 3개 선언
reg [20:0] y5_0, y5_1;                 // 2개 선언
reg [21:0] y6_final;                   // 최종 결과 선언

reg vld_i_d1, vld_i_d2, vld_i_d3, vld_i_d4, vld_i_d5, vld_i_d6;

//-------------------------------------------------
// Reduction tree (로직은 시연님 코드를 유지하며 변수명 보정)
//-------------------------------------------------

// Level 1: 36 -> 18
always @(posedge clk or negedge rstn) begin
    if (!rstn) begin
        y1_00 <= 0; y1_01 <= 0; y1_02 <= 0; y1_03 <= 0; y1_04 <= 0; y1_05 <= 0; y1_06 <= 0; y1_07 <= 0;
        y1_08 <= 0; y1_09 <= 0; y1_10 <= 0; y1_11 <= 0; y1_12 <= 0; y1_13 <= 0; y1_14 <= 0; y1_15 <= 0;
        y1_16 <= 0; y1_17 <= 0;
    end else begin
        y1_00 <= $signed(mul_00) + $signed(mul_01); y1_01 <= $signed(mul_02) + $signed(mul_03);
        y1_02 <= $signed(mul_04) + $signed(mul_05); y1_03 <= $signed(mul_06) + $signed(mul_07);
        y1_04 <= $signed(mul_08) + $signed(mul_09); y1_05 <= $signed(mul_10) + $signed(mul_11);
        y1_06 <= $signed(mul_12) + $signed(mul_13); y1_07 <= $signed(mul_14) + $signed(mul_15);
        y1_08 <= $signed(mul_16) + $signed(mul_17); y1_09 <= $signed(mul_18) + $signed(mul_19);
        y1_10 <= $signed(mul_20) + $signed(mul_21); y1_11 <= $signed(mul_22) + $signed(mul_23);
        y1_12 <= $signed(mul_24) + $signed(mul_25); y1_13 <= $signed(mul_26) + $signed(mul_27);
        y1_14 <= $signed(mul_28) + $signed(mul_29); y1_15 <= $signed(mul_30) + $signed(mul_31);
        y1_16 <= $signed(mul_32) + $signed(mul_33); y1_17 <= $signed(mul_34) + $signed(mul_35);
    end
end

// Level 2: 18 -> 9
always@(posedge clk, negedge rstn) begin
    if(!rstn) begin
        y2_0 <= 0; y2_1 <= 0; y2_2 <= 0; y2_3 <= 0; y2_4 <= 0; y2_5 <= 0; y2_6 <= 0; y2_7 <= 0; y2_8 <= 0;
    end else begin 
        y2_0 <= $signed(y1_00) + $signed(y1_01); y2_1 <= $signed(y1_02) + $signed(y1_03);
        y2_2 <= $signed(y1_04) + $signed(y1_05); y2_3 <= $signed(y1_06) + $signed(y1_07);
        y2_4 <= $signed(y1_08) + $signed(y1_09); y2_5 <= $signed(y1_10) + $signed(y1_11);
        y2_6 <= $signed(y1_12) + $signed(y1_13); y2_7 <= $signed(y1_14) + $signed(y1_15);
        y2_8 <= $signed(y1_16) + $signed(y1_17);
    end
end

// Level 3: 9 -> 5
always@(posedge clk, negedge rstn) begin
    if(!rstn) begin
        y3_0 <= 0; y3_1 <= 0; y3_2 <= 0; y3_3 <= 0; y3_4 <= 0;
    end else begin 
        y3_0 <= $signed(y2_0) + $signed(y2_1);
        y3_1 <= $signed(y2_2) + $signed(y2_3);
        y3_2 <= $signed(y2_4) + $signed(y2_5);
        y3_3 <= $signed(y2_6) + $signed(y2_7);
        y3_4 <= $signed(y2_8); // Pass-through
    end
end

// Level 4: 5 -> 3
always@(posedge clk, negedge rstn) begin
    if(!rstn) begin
        y4_0 <= 0; y4_1 <= 0; y4_2 <= 0;
    end else begin 
        y4_0 <= $signed(y3_0) + $signed(y3_1);
        y4_1 <= $signed(y3_2) + $signed(y3_3);
        y4_2 <= $signed(y3_4); // Pass-through
    end
end

// Level 5: 3 -> 2
always@(posedge clk, negedge rstn) begin
    if(!rstn) begin
        y5_0 <= 0; y5_1 <= 0;
    end else begin 
        y5_0 <= $signed(y4_0) + $signed(y4_1);
        y5_1 <= $signed(y4_2); // Pass-through
    end
end

// Level 6: 2 -> 1
always@(posedge clk, negedge rstn) begin
    if(!rstn) y6_final <= 0;
    else      y6_final <= $signed(y5_0) + $signed(y5_1);
end

//-------------------------------------------------
// Valid signal - 파이프라인 지연 6클럭
//-------------------------------------------------
always@(posedge clk, negedge rstn) begin
    if(!rstn) begin
        {vld_i_d6, vld_i_d5, vld_i_d4, vld_i_d3, vld_i_d2, vld_i_d1} <= 6'b0;
    end else begin 
        vld_i_d1 <= vld_i;
        vld_i_d2 <= vld_i_d1;
        vld_i_d3 <= vld_i_d2;
        vld_i_d4 <= vld_i_d3;
        vld_i_d5 <= vld_i_d4;
        vld_i_d6 <= vld_i_d5;
    end
end

// Output 연결 수정
assign vld_o = vld_i_d6;
assign acc_o = y6_final; 

endmodule