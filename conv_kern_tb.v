`timescale 1ns / 1ns

module conv_kern_tb;
`include "../src/define.v"

// Clock
parameter CLK_PERIOD = 10;   //100MHz
reg clk;
reg rstn;

// MACs, Conv kernels --> Edited according to the revised version of mac_334_2.v (by DHK)
reg         ctrl_data_run;
reg         vld_i;
reg [287:0] win[0:3];
reg [383:0] din;
wire[ 21:0] acc_o1[0:3];
wire[ 21:0] acc_o2[0:3];
wire        vld_o[0:3];

initial begin
   clk = 1'b1;
   forever #(CLK_PERIOD/2) clk = ~clk;
end
//--------------------------------------------------------------------
// Load input feature maps and parameters
//--------------------------------------------------------------------
reg  [IFM_WORD_SIZE_32-1:0] in_img[0:IFM_DATA_SIZE_32-1];  // Infmap
reg  [IFM_WORD_SIZE_32-1:0] filter[0:WGT_DATA_SIZE   -1];	// Filter
reg  preload;


// Load memory from file
integer i;	
initial begin: PROC_SimmemLoad
	
	// Inputs
	for (i = 0; i< IFM_DATA_SIZE_32; i=i+1) begin
		in_img[i] = 0;
	end
	$display ("Loading input feature maps from file: %s", IFM_FILE_32);
	$readmemh(IFM_FILE_32, in_img);
	
	// Filters
	for (i = 0; i< WGT_DATA_SIZE; i=i+1) begin
		filter[i] = 0;
	end
	$display ("Loading input feature maps from file: %s", WGT_FILE);
	$readmemh(WGT_FILE, filter);	
end

//--------------------------------------------------------------------
// Test vector
//--------------------------------------------------------------------
integer j;
integer row, col;
integer k, m;
initial begin
	// Initialization
   rstn = 1'b0;         // Reset, low active   
   preload = 1'b0;
   ctrl_data_run  = 1'b0;	
   row = 0; col = 0;
	// Reset and check preloaded filters
   #(4*CLK_PERIOD) rstn = 1'b1; 
   #(100*CLK_PERIOD) 
        @(posedge clk)
            preload = 1'b1;
	// Show the filter			
   #(100*CLK_PERIOD) 
        @(posedge clk)
		for (j=0; j < No; j=j+1) begin
			$display("Filter och=%02d: \n",j);
			for(i = 0; i < 3; i = i + 1) begin
				$display("%d\t%d\t%d",
					$signed(filter[(j*Fx*Fy*Ni) + (3*i  )][7:0]),
					$signed(filter[(j*Fx*Fy*Ni) + (3*i+1)][7:0]),
					$signed(filter[(j*Fx*Fy*Ni) + (3*i+2)][7:0]));
			end
			$display("\n");						
		end
		
   #(100*CLK_PERIOD) 
        @(posedge clk)
            preload = 1'b0;		
			
	// *****************************************			
	// Loop for convolutions
	// *****************************************		
	//{{{
   #(100*CLK_PERIOD) 
        for(row = 0; row < IFM_HEIGHT; row = row + 1)	begin 
			@(posedge clk)
				ctrl_data_run  = 0;
			#(100*CLK_PERIOD) @(posedge clk);
				ctrl_data_run  = 1;	
			for (col = 0; col < IFM_WIDTH; col = col + 1) begin 				
				@(posedge clk) begin 
					if(col == IFM_WIDTH-1)
						ctrl_data_run = 0;
				end 				
			end 
		end
	@(posedge clk)
            ctrl_data_run = 1'b0;			
	//}}}
   #(100*CLK_PERIOD) 
         @(posedge clk) $stop;		
end

// Generate din, win
// 경계 조건 검사
wire is_first_row = (row == 0) ? 1'b1: 1'b0;
wire is_last_row  = (row == IFM_HEIGHT-1) ? 1'b1: 1'b0;
wire is_first_col = (col == 0) ? 1'b1: 1'b0;
wire is_last_col  = (col == IFM_WIDTH-1) ? 1'b1 : 1'b0;
wire is_r3_oob    = (row >= IFM_HEIGHT-2) ? 1'b1 : 1'b0; // row+2가 이미지 범위를 벗어나는지 체크

// 32-bit (4개 입력 채널) 데이터를 픽셀 단위로 미리 가져오기 (Zero-padding 적용)
wire [31:0] img_r0_c0 = (is_first_row || is_first_col) ? 32'd0 : in_img[(row-1) * IFM_WIDTH + (col-1)];
wire [31:0] img_r0_c1 = (is_first_row                ) ? 32'd0 : in_img[(row-1) * IFM_WIDTH +  col   ];
wire [31:0] img_r0_c2 = (is_first_row || is_last_col ) ? 32'd0 : in_img[(row-1) * IFM_WIDTH + (col+1)];

wire [31:0] img_r1_c0 = (                is_first_col) ? 32'd0 : in_img[ row    * IFM_WIDTH + (col-1)];
wire [31:0] img_r1_c1 =                                          in_img[ row    * IFM_WIDTH +  col   ];
wire [31:0] img_r1_c2 = (                is_last_col ) ? 32'd0 : in_img[ row    * IFM_WIDTH + (col+1)];

wire [31:0] img_r2_c0 = (is_last_row  || is_first_col) ? 32'd0 : in_img[(row+1) * IFM_WIDTH + (col-1)];
wire [31:0] img_r2_c1 = (is_last_row                 ) ? 32'd0 : in_img[(row+1) * IFM_WIDTH +  col   ];
wire [31:0] img_r2_c2 = (is_last_row  || is_last_col ) ? 32'd0 : in_img[(row+1) * IFM_WIDTH + (col+1)];

// x2 연산 (phys_idx+3)을 위한 row+2 데이터
wire [31:0] img_r3_c0 = (is_r3_oob    || is_first_col) ? 32'd0 : in_img[(row+2) * IFM_WIDTH + (col-1)];
wire [31:0] img_r3_c1 = (is_r3_oob                   ) ? 32'd0 : in_img[(row+2) * IFM_WIDTH +  col   ];
wire [31:0] img_r3_c2 = (is_r3_oob    || is_last_col ) ? 32'd0 : in_img[(row+2) * IFM_WIDTH + (col+1)];

always@(*) begin
    vld_i = 0;
    din = 384'd0;
    win[0] = 0;
    win[1] = 0;
    win[2] = 0;
    win[3] = 0;

    if(ctrl_data_run) begin
        vld_i = 1;

        // 1. Tiled IFM data (din: 48 bytes)
        // 입력 채널 4개(k=0~3)에 대해 각각 12바이트(4행 x 3열)씩 매핑
        for (k = 0; k < 4; k = k + 1) begin
            // row 0
            din[k*96 +  0 +: 8] = img_r0_c0[k*8 +: 8];
            din[k*96 +  8 +: 8] = img_r0_c1[k*8 +: 8];
            din[k*96 + 16 +: 8] = img_r0_c2[k*8 +: 8];
            // row 1
            din[k*96 + 24 +: 8] = img_r1_c0[k*8 +: 8];
            din[k*96 + 32 +: 8] = img_r1_c1[k*8 +: 8];
            din[k*96 + 40 +: 8] = img_r1_c2[k*8 +: 8];
            // row 2
            din[k*96 + 48 +: 8] = img_r2_c0[k*8 +: 8];
            din[k*96 + 56 +: 8] = img_r2_c1[k*8 +: 8];
            din[k*96 + 64 +: 8] = img_r2_c2[k*8 +: 8];
            // row 3 (x2 출력을 위해 shift된 데이터)
            din[k*96 + 72 +: 8] = img_r3_c0[k*8 +: 8];
            din[k*96 + 80 +: 8] = img_r3_c1[k*8 +: 8];
            din[k*96 + 88 +: 8] = img_r3_c2[k*8 +: 8];
        end

        // 2. Tiled Filters (win: 36 bytes per MAC)
        // j: 출력 채널 (0~3), k: 입력 채널 (0~3), m: 3x3 윈도우 픽셀 (0~8)
        for (j = 0; j < 4; j = j + 1) begin 	
            for (k = 0; k < 4; k = k + 1) begin
                for (m = 0; m < 9; m = m + 1) begin
                    // filter 메모리는 (출력채널 x 36) + (입력채널 x 9) + 픽셀 위치로 저장되어 있다고 가정
                    win[j][(k*9 + m)*8 +: 8] = filter[(j*36) + (k*9) + m][7:0];
                end
            end
        end 
    end    
end 
//-------------------------------------------
// DUT: MACs
//-------------------------------------------
mac_334_2 u_mac_00(
./*input 		 */clk	(clk	 ), 
./*input 		 */rstn	(rstn	 ), 
./*input 		 */vld_i(vld_i	 ), 
./*input [127:0] */win	(win[0]	 ), 
./*input [127:0] */din	(din	 ),
./* 새로운 출력 1 */ acc_o1 (acc_o1[0]), 
./* 새로운 출력 2 */ acc_o2 (acc_o2[0]),
./*output        */vld_o(vld_o[0])
);
mac_334_2 u_mac_01(
./*input 		 */clk	(clk	 ), 
./*input 		 */rstn	(rstn	 ), 
./*input 		 */vld_i(vld_i	 ), 
./*input [127:0] */win	(win[1]	 ), 
./*input [127:0] */din	(din	 ),
./* 새로운 출력 1 */ acc_o1 (acc_o1[1]), 
./* 새로운 출력 2 */ acc_o2 (acc_o2[1]),
./*output        */vld_o(vld_o[1])
);
mac_334_2 u_mac_02(
./*input 		 */clk	(clk	 ), 
./*input 		 */rstn	(rstn	 ), 
./*input 		 */vld_i(vld_i	 ), 
./*input [127:0] */win	(win[2]	 ), 
./*input [127:0] */din	(din	 ),
./* 새로운 출력 1 */ acc_o1 (acc_o1[2]), 
./* 새로운 출력 2 */ acc_o2 (acc_o2[2]),
./*output        */vld_o(vld_o[2])
);
mac_334_2 u_mac_03(
./*input 		 */clk	(clk	 ), 
./*input 		 */rstn	(rstn	 ), 
./*input 		 */vld_i(vld_i	 ), 
./*input [127:0] */win	(win[3]	 ), 
./*input [127:0] */din	(din	 ),
./* 새로운 출력 1 */ acc_o1 (acc_o1[3]), 
./* 새로운 출력 2 */ acc_o2 (acc_o2[3]),
./*output        */vld_o(vld_o[3])
);

//--------------------------------------------------------------------
// For debugging: INPUTs/Outputs
//--------------------------------------------------------------------
// Output feature maps
//{{{
// acc_o1 결과 (기존 유지)
wire [7:0] conv_out_acc1_ch00 = acc_o1[0][21:14];
wire [7:0] conv_out_acc1_ch01 = acc_o1[1][21:14];
wire [7:0] conv_out_acc1_ch02 = acc_o1[2][21:14];
wire [7:0] conv_out_acc1_ch03 = acc_o1[3][21:14];

// acc_o2 결과 (이름 변경)
wire [7:0] conv_out_acc2_ch00 = acc_o2[0][21:14];
wire [7:0] conv_out_acc2_ch01 = acc_o2[1][21:14];
wire [7:0] conv_out_acc2_ch02 = acc_o2[2][21:14];
wire [7:0] conv_out_acc2_ch03 = acc_o2[3][21:14];

// Revised according to the revised version of mac_334_2.v (by DHK)

bmp_image_writer #(.OUTFILE(CONV_OUTPUT_IMG00),.WIDTH(IFM_WIDTH),.HEIGHT(IFM_HEIGHT))
u_acc1_img_ch0(
	./*input 			*/clk		(clk		  ),
	./*input 			*/rstn		(rstn		  ),
	./*input [WI-1:0] 	*/din		(conv_out_acc1_ch00),
	./*input 			*/vld		(vld_o[0]	  ),
	./*output reg 		*/frame_done(		      )
);
bmp_image_writer #(.OUTFILE(CONV_OUTPUT_IMG01),.WIDTH(IFM_WIDTH),.HEIGHT(IFM_HEIGHT))
u_acc1_img_ch1(
	./*input 			*/clk		(clk		  ),
	./*input 			*/rstn		(rstn		  ),
	./*input [WI-1:0] 	*/din		(conv_out_acc1_ch01),
	./*input 			*/vld		(vld_o[0]	  ),
	./*output reg 		*/frame_done(		      )
);
bmp_image_writer #(.OUTFILE(CONV_OUTPUT_IMG02),.WIDTH(IFM_WIDTH),.HEIGHT(IFM_HEIGHT))
u_acc1_img_ch2(
	./*input 			*/clk		(clk		  ),
	./*input 			*/rstn		(rstn		  ),
	./*input [WI-1:0] 	*/din		(conv_out_acc1_ch02),
	./*input 			*/vld		(vld_o[0]	  ),
	./*output reg 		*/frame_done(		      )
);
bmp_image_writer #(.OUTFILE(CONV_OUTPUT_IMG03),.WIDTH(IFM_WIDTH),.HEIGHT(IFM_HEIGHT))
u_acc1_img_ch3(
	./*input 			*/clk		(clk		  ),
	./*input 			*/rstn		(rstn		  ),
	./*input [WI-1:0] 	*/din		(conv_out_acc1_ch03),
	./*input 			*/vld		(vld_o[0]	  ),
	./*output reg 		*/frame_done(		      )
);

// =======================================================
// acc_o2 결과를 이미지로 저장하는 Writer 추가
// =======================================================

bmp_image_writer #(.OUTFILE("out_acc2_ch00.bmp"), .WIDTH(IFM_WIDTH), .HEIGHT(IFM_HEIGHT))
u_acc2_img_ch0(
	.clk		(clk		        ),
	.rstn		(rstn		        ),
	.din		(conv_out_acc2_ch00 ), // acc2 결과 연결
	.vld		(vld_o[0]	        ), // 출력 유효 타이밍은 acc1과 같으므로 vld_o[0] 사용
	.frame_done (		            )
);

bmp_image_writer #(.OUTFILE("out_acc2_ch01.bmp"), .WIDTH(IFM_WIDTH), .HEIGHT(IFM_HEIGHT))
u_acc2_img_ch1(
	.clk		(clk		        ),
	.rstn		(rstn		        ),
	.din		(conv_out_acc2_ch01 ),
	.vld		(vld_o[0]	        ),
	.frame_done (		            )
);

bmp_image_writer #(.OUTFILE("out_acc2_ch02.bmp"), .WIDTH(IFM_WIDTH), .HEIGHT(IFM_HEIGHT))
u_acc2_img_ch2(
	.clk		(clk		        ),
	.rstn		(rstn		        ),
	.din		(conv_out_acc2_ch02 ),
	.vld		(vld_o[0]	        ),
	.frame_done (		            )
);

bmp_image_writer #(.OUTFILE("out_acc2_ch03.bmp"), .WIDTH(IFM_WIDTH), .HEIGHT(IFM_HEIGHT))
u_acc2_img_ch3(
	.clk		(clk		        ),
	.rstn		(rstn		        ),
	.din		(conv_out_acc2_ch03 ),
	.vld		(vld_o[0]	        ),
	.frame_done (		            )
);

//}}}	
//**********************************************************************
//{{{
reg 		dbg_write_image;
reg 		dbg_write_image_done;
reg [31:0]	dbg_pix_idx;
always @(posedge clk, negedge rstn) begin
	if(!rstn) begin
		dbg_write_image 		<= 0;
		dbg_write_image_done 	<= 0;
		dbg_pix_idx 			<= 0;
	end 
	else begin 
		if(dbg_write_image) begin 
			if(dbg_pix_idx < IFM_DATA_SIZE_32) begin 
				if(dbg_pix_idx == IFM_DATA_SIZE_32 - 1) begin 
					dbg_write_image 		<= 0;
					dbg_write_image_done 	<= 1;
					dbg_pix_idx 			<= 0;		
				end 
				else 
					dbg_pix_idx <= dbg_pix_idx + 1;
			end 
		end 
		else if(preload) begin
			dbg_write_image 		<= 1;
			dbg_write_image_done 	<= 0;
			dbg_pix_idx 			<= 0;			
		end
	end 
end
bmp_image_writer #(.OUTFILE(CONV_INPUT_IMG00),.WIDTH(IFM_WIDTH),.HEIGHT(IFM_HEIGHT))
u_ifm_img_ch0(
	./*input 			*/clk		(clk					   ),
	./*input 			*/rstn		(rstn				       ),
	./*input [WI-1:0] 	*/din		(in_img[dbg_pix_idx][7:0]  ),
	./*input 			*/vld		(dbg_write_image		   ),
	./*output reg 		*/frame_done(						   )
);
bmp_image_writer #(.OUTFILE(CONV_INPUT_IMG01),.WIDTH(IFM_WIDTH),.HEIGHT(IFM_HEIGHT))
u_ifm_img_ch1(
	./*input 			*/clk		(clk					   ),
	./*input 			*/rstn		(rstn				       ),
	./*input [WI-1:0] 	*/din		(in_img[dbg_pix_idx][15:8] ),
	./*input 			*/vld		(dbg_write_image		   ),
	./*output reg 		*/frame_done(						   )
);
bmp_image_writer #(.OUTFILE(CONV_INPUT_IMG02),.WIDTH(IFM_WIDTH),.HEIGHT(IFM_HEIGHT))
u_ifm_img_ch2(
	./*input 			*/clk		(clk					   ),
	./*input 			*/rstn		(rstn				       ),
	./*input [WI-1:0] 	*/din		(in_img[dbg_pix_idx][23:16]),
	./*input 			*/vld		(dbg_write_image		   ),
	./*output reg 		*/frame_done(						   )
);
bmp_image_writer #(.OUTFILE(CONV_INPUT_IMG03),.WIDTH(IFM_WIDTH),.HEIGHT(IFM_HEIGHT))
u_ifm_img_ch3(
	./*input 			*/clk		(clk					   ),
	./*input 			*/rstn		(rstn				       ),
	./*input [WI-1:0] 	*/din		(in_img[dbg_pix_idx][31:24]),
	./*input 			*/vld		(dbg_write_image		   ),
	./*output reg 		*/frame_done(						   )
);

//}}}
endmodule