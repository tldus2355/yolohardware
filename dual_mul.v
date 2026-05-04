`timescale 1ns / 1ps

module dual_mul(
    input clk, 
    input [7:0] w, 
    input [7:0] x1,
    input [7:0] x2,
    output[15:0] y1,
    output[15:0] y2
);
`include "user_define_h.v"

`ifdef FPGA     
    reg [4:0] x1_sign_delay = 5'b0; 
    reg [4:0] x2_sign_delay = 5'b0;
    reg [4:0] w_sign_delay  = 5'b0;

    always @(posedge clk) begin
        x1_sign_delay <= {x1_sign_delay[3:0], x1[7]};
        x2_sign_delay <= {x2_sign_delay[3:0], x2[7]};
        w_sign_delay  <= {w_sign_delay[3:0],  w[7]};
    end
    
    wire [24:0] dsp_A;
    wire [17:0] dsp_B;
    wire [47:0] dsp_P;

    wire [7:0] ax1 = x1[7] ? (~x1 + 1'b1) : x1;
    wire [7:0] ax2 = x2[7] ? (~x2 + 1'b1) : x2;
    wire [7:0] aw  = w[7]  ? (~w + 1'b1)  : w;

    assign dsp_A = {1'b0, ax2, 8'b0, ax1};
    assign dsp_B = {10'b0, aw};

    xbip_dsp48_macro_0 u_dsp(.CLK(clk), .A(dsp_A), .B(dsp_B), .C(48'b0), .P(dsp_P));

    // 같은 클럭에서 부호를 먼저 추출하고 reg 값 밀어쓰기 할 것을 기대했으나
    // 밀어쓰기가 먼저 이루어져서 부호를 4번째 칸에 있는 것을 읽게 설계함
    // 뭔가 이해를 잘 못했긴 했는데 일단 동작하니 냅둘 것
    wire sign_y1 = x1_sign_delay[4] ^ w_sign_delay[4];
    wire sign_y2 = x2_sign_delay[4] ^ w_sign_delay[4];

    assign y1 = sign_y1 ? (~dsp_P[15:0] + 1'b1)  : dsp_P[15:0];
    assign y2 = sign_y2 ? (~dsp_P[31:16] + 1'b1) : dsp_P[31:16];

`else 
    reg [15:0] dsp_P1[0:3];
    reg [15:0] dsp_P2[0:3];
    
    always @(posedge clk) begin 
        dsp_P1[0] <= $signed(w) * $signed(x1);
        dsp_P2[0] <= $signed(w) * $signed(x2);
        
        dsp_P1[1] <= dsp_P1[0]; dsp_P1[2] <= dsp_P1[1]; dsp_P1[3] <= dsp_P1[2];
        dsp_P2[1] <= dsp_P2[0]; dsp_P2[2] <= dsp_P2[1]; dsp_P2[3] <= dsp_P2[2];
    end 
    
    assign y1 = dsp_P1[3];
    assign y2 = dsp_P2[3];
`endif  
endmodule
