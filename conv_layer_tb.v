`timescale 1ns / 1ns

module conv_layer_tb;
`include "../src/define.v"

// Clock
parameter CLK_PERIOD = 10;   //100MHz
reg clk;
reg rstn;

// MACs, Conv kernels (수정됨: 비트 폭 확장 및 출력 단자 분리)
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
reg  [IFM_WORD_SIZE_32-1:0] in_img[0:IFM_DATA_SIZE_32-1];
// Infmap
reg  [IFM_WORD_SIZE_32-1:0] filter[0:WGT_DATA_SIZE   -1];	// Filter
reg  preload;

// Load memory from file
integer i,j,k;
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

integer row, col, chn;
initial begin
	// Initialization
   rstn = 1'b0;
   // Reset, low active   
   preload = 1'b0;
   ctrl_data_run  = 1'b0;	
   row = 0;
   col = 0; chn = 0;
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
				for (chn = 0; chn < IFM_CHANNEL; chn = chn + 1) begin 				
					@(posedge clk) begin 
						if((col == IFM_WIDTH-1) && (chn == IFM_CHANNEL-1))
							ctrl_data_run = 0;
					end 
				end
			end 
		end
	@(posedge clk)
            ctrl_data_run = 1'b0;
//}}}
   #(100*CLK_PERIOD) 
		$display("Layer done !!!");
        $stop;		
end

// Generate din, win (기존 로직 유지, 확장된 비트의 하위에만 값이 들어감)
wire is_first_row = (row == 0) ? 1'b1: 1'b0;
wire is_last_row  = (row == IFM_HEIGHT-1) ? 1'b1: 1'b0;
wire is_first_col = (col == 0) ? 1'b1: 1'b0;
wire is_last_col  = (col == IFM_WIDTH-1) ? 1'b1 : 1'b0;

always@(*) begin
	vld_i = 0;
    din = 384'd0;
    win[0] = 288'd0;
	win[1] = 288'd0;
	win[2] = 288'd0;
	win[3] = 288'd0;
    if(ctrl_data_run) begin
		vld_i = 1;
		// Tiled IFM data
        din[ 7: 0] = (is_first_row || is_first_col) ? 8'd0 : in_img[(row-1) * IFM_WIDTH + (col-1)][chn*8+:8];
        din[15: 8] = (is_first_row                ) ? 8'd0 : in_img[(row-1) * IFM_WIDTH +  col   ][chn*8+:8];
        din[23:16] = (is_first_row || is_last_col ) ? 8'd0 : in_img[(row-1) * IFM_WIDTH + (col+1)][chn*8+:8];
		
        din[31:24] = (                is_first_col) ? 8'd0 : in_img[ row    * IFM_WIDTH + (col-1)][chn*8+:8];
        din[39:32] =                                         in_img[ row    * IFM_WIDTH +  col   ][chn*8+:8];
        din[47:40] = (                is_last_col ) ? 8'd0 : in_img[ row    * IFM_WIDTH + (col+1)][chn*8+:8];
        
		din[55:48] = (is_last_row ||  is_first_col) ? 8'd0 : in_img[(row+1) * IFM_WIDTH + (col-1)][chn*8+:8];
        din[63:56] = (is_last_row                 ) ? 8'd0 : in_img[(row+1) * IFM_WIDTH +  col   ][chn*8+:8];
        din[71:64] = (is_last_row ||  is_last_col ) ? 8'd0 : in_img[(row+1) * IFM_WIDTH + (col+1)][chn*8+:8];
		
		// Tiled Filters
		for(j = 0; j < 4; j=j+1) begin 	// Four sets <=> Four output channels
			win[j][ 7: 0] = filter[(j*Fx*Fy*Ni) + chn*9    ][7:0];
			win[j][15: 8] = filter[(j*Fx*Fy*Ni) + chn*9 + 1][7:0];
			win[j][23:16] = filter[(j*Fx*Fy*Ni) + chn*9 + 2][7:0];
			win[j][31:24] = filter[(j*Fx*Fy*Ni) + chn*9 + 3][7:0];
			win[j][39:32] = filter[(j*Fx*Fy*Ni) + chn*9 + 4][7:0];
			win[j][47:40] = filter[(j*Fx*Fy*Ni) + chn*9 + 5][7:0];			
			win[j][55:48] = filter[(j*Fx*Fy*Ni) + chn*9 + 6][7:0];
			win[j][63:56] = filter[(j*Fx*Fy*Ni) + chn*9 + 7][7:0];
			win[j][71:64] = filter[(j*Fx*Fy*Ni) + chn*9 + 8][7:0];
		end 
    end    
end 

//-------------------------------------------
// DUT: MACs (수정됨: acc_o1, acc_o2 연결)
//-------------------------------------------
mac_334_2 u_mac_00(
	.clk	(clk	 ), 
	.rstn	(rstn	 ), 
	.vld_i(vld_i	 ), 
	.win	(win[0]	 ), 
	.din	(din	 ),
	.acc_o1 (acc_o1[0]), 
	.acc_o2 (acc_o2[0]),
	.vld_o(vld_o[0])
);
mac_334_2 u_mac_01(
	.clk	(clk	 ), 
	.rstn	(rstn	 ), 
	.vld_i(vld_i	 ), 
	.win	(win[1]	 ), 
	.din	(din	 ),
	.acc_o1 (acc_o1[1]), 
	.acc_o2 (acc_o2[1]),
	.vld_o(vld_o[1])
);
mac_334_2 u_mac_02(
	.clk	(clk	 ), 
	.rstn	(rstn	 ), 
	.vld_i(vld_i	 ), 
	.win	(win[2]	 ), 
	.din	(din	 ),
	.acc_o1 (acc_o1[2]), 
	.acc_o2 (acc_o2[2]),
	.vld_o(vld_o[2])
);
mac_334_2 u_mac_03(
	.clk	(clk	 ), 
	.rstn	(rstn	 ), 
	.vld_i(vld_i	 ), 
	.win	(win[3]	 ), 
	.din	(din	 ),
	.acc_o1 (acc_o1[3]), 
	.acc_o2 (acc_o2[3]),
	.vld_o(vld_o[3])
);

//--------------------------------------------------------------------
// Accumulation (수정됨: psum1, psum2 분리)
//--------------------------------------------------------------------
reg [15:0] chn_idx;
reg [31:0] psum1[0:3];
reg [31:0] psum2[0:3];
wire valid_out = vld_o[0];

always@(posedge clk, negedge rstn) begin 
	if(!rstn) begin 
		chn_idx <= 0;
	end 
	else begin
		if(valid_out) begin 
			if(chn_idx == IFM_CHANNEL-1) 
				chn_idx <= 0;
			else 
				chn_idx <= chn_idx + 1;
		end  
	end 
end 

reg write_pixel_ena;
always@(posedge clk, negedge rstn) begin 
	if(!rstn) begin 
		psum1[0] <= 0; psum1[1] <= 0; psum1[2] <= 0; psum1[3] <= 0;
		psum2[0] <= 0; psum2[1] <= 0; psum2[2] <= 0; psum2[3] <= 0;
		write_pixel_ena <= 0;		
	end 
	else begin
		if(valid_out) begin 
			if(chn_idx == 0) begin 
				psum1[0] <= $signed(acc_o1[0]); psum1[1] <= $signed(acc_o1[1]); psum1[2] <= $signed(acc_o1[2]); psum1[3] <= $signed(acc_o1[3]);
				psum2[0] <= $signed(acc_o2[0]); psum2[1] <= $signed(acc_o2[1]); psum2[2] <= $signed(acc_o2[2]); psum2[3] <= $signed(acc_o2[3]);
			end 
			else begin 
				psum1[0] <= $signed(psum1[0]) + $signed(acc_o1[0]);
				psum1[1] <= $signed(psum1[1]) + $signed(acc_o1[1]);
				psum1[2] <= $signed(psum1[2]) + $signed(acc_o1[2]);
				psum1[3] <= $signed(psum1[3]) + $signed(acc_o1[3]);
				
				psum2[0] <= $signed(psum2[0]) + $signed(acc_o2[0]);
				psum2[1] <= $signed(psum2[1]) + $signed(acc_o2[1]);
				psum2[2] <= $signed(psum2[2]) + $signed(acc_o2[2]);
				psum2[3] <= $signed(psum2[3]) + $signed(acc_o2[3]);
			end 

			if(chn_idx == IFM_CHANNEL-1)
				write_pixel_ena <= 1;
			else 
				write_pixel_ena <= 0; 
		end  
		else
			write_pixel_ena <= 0;
	end 
end

//--------------------------------------------------------------------
// Activation + Quantization (Descaling) (수정됨: acc1, acc2 개별 처리)
//--------------------------------------------------------------------
wire [31:0]  psum1_act0 = write_pixel_ena ? ((psum1[0][31]==1)?0:psum1[0]): 0;
wire [31:0]  psum1_act1 = write_pixel_ena ? ((psum1[1][31]==1)?0:psum1[1]): 0;
wire [31:0]  psum1_act2 = write_pixel_ena ? ((psum1[2][31]==1)?0:psum1[2]): 0;
wire [31:0]  psum1_act3 = write_pixel_ena ? ((psum1[3][31]==1)?0:psum1[3]): 0;

wire [31:0]  psum2_act0 = write_pixel_ena ? ((psum2[0][31]==1)?0:psum2[0]): 0;
wire [31:0]  psum2_act1 = write_pixel_ena ? ((psum2[1][31]==1)?0:psum2[1]): 0;
wire [31:0]  psum2_act2 = write_pixel_ena ? ((psum2[2][31]==1)?0:psum2[2]): 0;
wire [31:0]  psum2_act3 = write_pixel_ena ? ((psum2[3][31]==1)?0:psum2[3]): 0;

// Descaling: * 1/2^11
wire [7:0] conv_out_acc1_ch00 = write_pixel_ena?((psum1_act0[31:7]>255)?255:psum1_act0[14:7]):0;
wire [7:0] conv_out_acc1_ch01 = write_pixel_ena?((psum1_act1[31:7]>255)?255:psum1_act1[14:7]):0; 	
wire [7:0] conv_out_acc1_ch02 = write_pixel_ena?((psum1_act2[31:7]>255)?255:psum1_act2[14:7]):0;	
wire [7:0] conv_out_acc1_ch03 = write_pixel_ena?((psum1_act3[31:7]>255)?255:psum1_act3[14:7]):0; 

wire [7:0] conv_out_acc2_ch00 = write_pixel_ena?((psum2_act0[31:7]>255)?255:psum2_act0[14:7]):0;
wire [7:0] conv_out_acc2_ch01 = write_pixel_ena?((psum2_act1[31:7]>255)?255:psum2_act1[14:7]):0; 	
wire [7:0] conv_out_acc2_ch02 = write_pixel_ena?((psum2_act2[31:7]>255)?255:psum2_act2[14:7]):0;	
wire [7:0] conv_out_acc2_ch03 = write_pixel_ena?((psum2_act3[31:7]>255)?255:psum2_act3[14:7]):0; 

// =======================================================
// acc_o1 결과 저장
// =======================================================
bmp_image_writer #(.OUTFILE(CONV_OUTPUT_IMG00),.WIDTH(IFM_WIDTH),.HEIGHT(IFM_HEIGHT))
u_acc1_img_ch0( .clk(clk), .rstn(rstn), .din(conv_out_acc1_ch00), .vld(write_pixel_ena), .frame_done() );

bmp_image_writer #(.OUTFILE(CONV_OUTPUT_IMG01),.WIDTH(IFM_WIDTH),.HEIGHT(IFM_HEIGHT))
u_acc1_img_ch1( .clk(clk), .rstn(rstn), .din(conv_out_acc1_ch01), .vld(write_pixel_ena), .frame_done() );

bmp_image_writer #(.OUTFILE(CONV_OUTPUT_IMG02),.WIDTH(IFM_WIDTH),.HEIGHT(IFM_HEIGHT))
u_acc1_img_ch2( .clk(clk), .rstn(rstn), .din(conv_out_acc1_ch02), .vld(write_pixel_ena), .frame_done() );

bmp_image_writer #(.OUTFILE(CONV_OUTPUT_IMG03),.WIDTH(IFM_WIDTH),.HEIGHT(IFM_HEIGHT))
u_acc1_img_ch3( .clk(clk), .rstn(rstn), .din(conv_out_acc1_ch03), .vld(write_pixel_ena), .frame_done() );

// =======================================================
// acc_o2 결과 저장 (추가됨)
// =======================================================
bmp_image_writer #(.OUTFILE("out_acc2_ch00.bmp"), .WIDTH(IFM_WIDTH), .HEIGHT(IFM_HEIGHT))
u_acc2_img_ch0( .clk(clk), .rstn(rstn), .din(conv_out_acc2_ch00), .vld(write_pixel_ena), .frame_done() );

bmp_image_writer #(.OUTFILE("out_acc2_ch01.bmp"), .WIDTH(IFM_WIDTH), .HEIGHT(IFM_HEIGHT))
u_acc2_img_ch1( .clk(clk), .rstn(rstn), .din(conv_out_acc2_ch01), .vld(write_pixel_ena), .frame_done() );

bmp_image_writer #(.OUTFILE("out_acc2_ch02.bmp"), .WIDTH(IFM_WIDTH), .HEIGHT(IFM_HEIGHT))
u_acc2_img_ch2( .clk(clk), .rstn(rstn), .din(conv_out_acc2_ch02), .vld(write_pixel_ena), .frame_done() );

bmp_image_writer #(.OUTFILE("out_acc2_ch03.bmp"), .WIDTH(IFM_WIDTH), .HEIGHT(IFM_HEIGHT))
u_acc2_img_ch3( .clk(clk), .rstn(rstn), .din(conv_out_acc2_ch03), .vld(write_pixel_ena), .frame_done() );

//**********************************************************************
// For debugging: INPUTs (기존 로직 유지)
//**********************************************************************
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
	.clk		(clk					   ),
	.rstn		(rstn				       ),
	.din		(in_img[dbg_pix_idx][7:0]  ),
	.vld		(dbg_write_image		   ),
	.frame_done(						   )
);
bmp_image_writer #(.OUTFILE(CONV_INPUT_IMG01),.WIDTH(IFM_WIDTH),.HEIGHT(IFM_HEIGHT))
u_ifm_img_ch1(
	.clk		(clk					   ),
	.rstn		(rstn				       ),
	.din		(in_img[dbg_pix_idx][15:8] ),
	.vld		(dbg_write_image		   ),
	.frame_done(						   )
);
bmp_image_writer #(.OUTFILE(CONV_INPUT_IMG02),.WIDTH(IFM_WIDTH),.HEIGHT(IFM_HEIGHT))
u_ifm_img_ch2(
	.clk		(clk					   ),
	.rstn		(rstn				       ),
	.din		(in_img[dbg_pix_idx][23:16]),
	.vld		(dbg_write_image		   ),
	.frame_done(						   )
);
bmp_image_writer #(.OUTFILE(CONV_INPUT_IMG03),.WIDTH(IFM_WIDTH),.HEIGHT(IFM_HEIGHT))
u_ifm_img_ch3(
	.clk		(clk					   ),
	.rstn		(rstn				       ),
	.din		(in_img[dbg_pix_idx][31:24]),
	.vld		(dbg_write_image		   ),
	.frame_done(						   )
);
endmodule