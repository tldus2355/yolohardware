`timescale 1ns / 1ps

module dual_mac_3x3x16 (
    input clk, 
    input rstn, 
    input vld_i, 
    input [1151:0] win, // 3 * 3 * 16 * 8bit 
    input [1535:0] din, // 3 * 4 * 16 * 8bit
    output[ 21:0] acc_o1,
    output[ 21:0] acc_o2,
    output        vld_o
);

//----------------------------------------------------------------------
// Signals
// 3 * 3 * 4
// x는 36개 들여오고
// y는 36 * 2 = 54개 내보냄
//----------------------------------------------------------------------
reg vld_i_d0, vld_i_d1, vld_i_d2, vld_i_d3;
//----------------------------------------------------------------------
// Components: Array of multipliers
//----------------------------------------------------------------------
// 1. 배열 선언 (미리 선언되어 있어야 함)
wire [15:0] y [0:35];
wire [15:0] yy [0:35];

// 2. generate 문으로 36개 자동 생성
genvar r, c; // r: 행(4번), c: 열(9번)
generate
    for (r = 0; r < 4; r = r + 1) begin : gen_row
        for (c = 0; c < 9; c = c + 1) begin : gen_col
            
            // 물리적 위치 계산 (12칸 간격으로 점프)
            // r=0: 0~8, r=1: 12~20, r=2: 24~32, r=3: 36~44
            localparam int phys_idx = r * 12 + c;
            
            // 결과값 저장을 위한 순차적 인덱스 (0~35)
            localparam int log_idx  = r * 9 + c;

            dual_mul u_inst (
                .clk(clk),
                .w  (win[log_idx*8+7 : log_idx*8]),
                .x1 (din[phys_idx*8+7 : phys_idx*8]),
                .x2 (din[(phys_idx+3)*8+7 : (phys_idx+3)*8]), // i+3 규칙 유지
                .y1 (y[log_idx]),
                .y2 (yy[log_idx])
            );
        end
    end
endgenerate

//----------------------------------------------------------------------
// Delays : mul이 4클럭 소요해서 4클럭 대기. 그리고 adder_tree가 6클럭 소모하는데, 이건 내부적으로 처리
//----------------------------------------------------------------------
always@(posedge clk, negedge rstn) begin
	if(!rstn) begin
	    vld_i_d0 <= 0;
		vld_i_d1 <= 0;
		vld_i_d2 <= 0;
		vld_i_d3 <= 0;
	end
	else begin 
		vld_i_d0 <= vld_i   ;
		vld_i_d1 <= vld_i_d0;
		vld_i_d2 <= vld_i_d1;
		vld_i_d3 <= vld_i_d2;
	end
end

//----------------------------------------------------------------------
// Adder Trees for y and yy
//----------------------------------------------------------------------
// 1. y[0:35]를 모두 합쳐서 acc_o1으로 내보내는 트리
adder_tree36 u_adder_tree_y (
    .clk   (clk),
    .rstn  (rstn),
    .vld_i (vld_i_d3),
    // y 배열의 각 요소를 mul_xx 포트에 개별적으로 매핑
    .mul_00(y[0]),  .mul_01(y[1]),  .mul_02(y[2]),  .mul_03(y[3]),
    .mul_04(y[4]),  .mul_05(y[5]),  .mul_06(y[6]),  .mul_07(y[7]),
    .mul_08(y[8]),  .mul_09(y[9]),  .mul_10(y[10]), .mul_11(y[11]),
    .mul_12(y[12]), .mul_13(y[13]), .mul_14(y[14]), .mul_15(y[15]),
    .mul_16(y[16]), .mul_17(y[17]), .mul_18(y[18]), .mul_19(y[19]),
    .mul_20(y[20]), .mul_21(y[21]), .mul_22(y[22]), .mul_23(y[23]),
    .mul_24(y[24]), .mul_25(y[25]), .mul_26(y[26]), .mul_27(y[27]),
    .mul_28(y[28]), .mul_29(y[29]), .mul_30(y[30]), .mul_31(y[31]),
    .mul_32(y[32]), .mul_33(y[33]), .mul_34(y[34]), .mul_35(y[35]),
    
    .acc_o (acc_o1), // 최종 결과 1
    .vld_o (vld_o)   // 유효 신호 (두 트리의 지연 시간이 같으므로 하나만 연결)
);

// 2. yy[0:35]를 모두 합쳐서 acc_o2로 내보내는 트리
adder_tree36 u_adder_tree_yy (
    .clk   (clk),
    .rstn  (rstn),
    .vld_i (vld_i_d3),
    // yy 배열의 각 요소를 mul_xx 포트에 개별적으로 매핑
    .mul_00(yy[0]),  .mul_01(yy[1]),  .mul_02(yy[2]),  .mul_03(yy[3]),
    .mul_04(yy[4]),  .mul_05(yy[5]),  .mul_06(yy[6]),  .mul_07(yy[7]),
    .mul_08(yy[8]),  .mul_09(yy[9]),  .mul_10(yy[10]), .mul_11(yy[11]),
    .mul_12(yy[12]), .mul_13(yy[13]), .mul_14(yy[14]), .mul_15(yy[15]),
    .mul_16(yy[16]), .mul_17(yy[17]), .mul_18(yy[18]), .mul_19(yy[19]),
    .mul_20(yy[20]), .mul_21(yy[21]), .mul_22(yy[22]), .mul_23(yy[23]),
    .mul_24(yy[24]), .mul_25(yy[25]), .mul_26(yy[26]), .mul_27(yy[27]),
    .mul_28(yy[28]), .mul_29(yy[29]), .mul_30(yy[30]), .mul_31(yy[31]),
    .mul_32(yy[32]), .mul_33(yy[33]), .mul_34(yy[34]), .mul_35(yy[35]),
    
    .acc_o (acc_o2), // 최종 결과 2
    .vld_o ()        // 위에서 이미 vld_o를 연결했으므로 비워둠
);

endmodule
