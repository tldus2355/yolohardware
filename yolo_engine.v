//----------------------------------------------------------------+
// Project: Deep Learning Hardware Design Contest
// Module: yolo_engine
// Description:
//		Load parameters and input feature map from DRAM via AXI4
//
// 2023.04.05 by NXT (truongnx@capp.snu.ac.kr)
//----------------------------------------------------------------+
module yolo_engine #(
    parameter AXI_WIDTH_AD = 32,
    parameter AXI_WIDTH_ID = 4,
    parameter AXI_WIDTH_DA = 32,
    parameter AXI_WIDTH_DS = AXI_WIDTH_DA/8,
    parameter OUT_BITS_TRANS = 18,
    /*
        WBUF : Weight 값을 저장하는 Buffer
        Adress Width : 버퍼 메모리 주소를 지정하는데 사용하는 비트 수
        Data Width : 한번에 저장하거나 처리하는 데이터의 양
        Data Size : 바이트로 환산 시 size
        요약하면 WBUF_DW size의 Buffer가 2^WBUF_AW개 있는 것
    */                                  
    parameter WBUF_AW = 9,          
    parameter WBUF_DW = 8*3*3*16,   
    parameter WBUF_DS = WBUF_DW/8,

    // Dram의 물리적 시작 주소
    // 시작 위치의 offset : offset 만큼 ram의 시작 주소부분을 비워둠. 비워둔 부분은 다른 곳에 사용
    parameter MEM_BASE_ADDR = 'h8000_0000,
    parameter MEM_DATA_BASE_ADDR = 4096
)
(
      input                          clk
    , input                          rstn

    // CPU가 yolo_engine한테 제공하는 데이터
    // dram에서 읽기 시작하는 주솟값, buffer에 작성하기 시작하는 주솟값, 레이어 수, 레이어 사이즈 등의 정보를 제공해야 한다.
    , input [31:0] i_ctrl_reg0    // network_start, // {debug_big(1), debug_buf_select(16), debug_buf_addr(9)}
    , input [31:0] i_ctrl_reg1    // Read address base
    , input [31:0] i_ctrl_reg2    // Write address base
	, input [31:0] i_ctrl_reg3    // Write address base

    // DMA Read와 관련된 Port들
    , output                         M_ARVALID
    , input                          M_ARREADY
    , output  [AXI_WIDTH_AD-1:0]     M_ARADDR
    , output  [AXI_WIDTH_ID-1:0]     M_ARID
    , output  [7:0]                  M_ARLEN
    , output  [2:0]                  M_ARSIZE
    , output  [1:0]                  M_ARBURST
    , output  [1:0]                  M_ARLOCK
    , output  [3:0]                  M_ARCACHE
    , output  [2:0]                  M_ARPROT
    , output  [3:0]                  M_ARQOS
    , output  [3:0]                  M_ARREGION
    , output  [3:0]                  M_ARUSER
    , input                          M_RVALID
    , output                         M_RREADY
    , input  [AXI_WIDTH_DA-1:0]      M_RDATA
    , input                          M_RLAST
    , input  [AXI_WIDTH_ID-1:0]      M_RID
    , input  [3:0]                   M_RUSER
    , input  [1:0]                   M_RRESP
    
    // DMA Write와 관련된 Port들
    , output                         M_AWVALID
    , input                          M_AWREADY
    , output  [AXI_WIDTH_AD-1:0]     M_AWADDR
    , output  [AXI_WIDTH_ID-1:0]     M_AWID
    , output  [7:0]                  M_AWLEN
    , output  [2:0]                  M_AWSIZE
    , output  [1:0]                  M_AWBURST
    , output  [1:0]                  M_AWLOCK
    , output  [3:0]                  M_AWCACHE
    , output  [2:0]                  M_AWPROT
    , output  [3:0]                  M_AWQOS
    , output  [3:0]                  M_AWREGION
    , output  [3:0]                  M_AWUSER
    
    , output                         M_WVALID
    , input                          M_WREADY
    , output  [AXI_WIDTH_DA-1:0]     M_WDATA
    , output  [AXI_WIDTH_DS-1:0]     M_WSTRB
    , output                         M_WLAST
    , output  [AXI_WIDTH_ID-1:0]     M_WID
    , output  [3:0]                  M_WUSER
    
    , input                          M_BVALID
    , output                         M_BREADY
    , input  [1:0]                   M_BRESP
    , input  [AXI_WIDTH_ID-1:0]      M_BID
    , input                          M_BUSER
    
    , output network_done
    , output network_done_led
    // For Debugging
    , output [AXI_WIDTH_DA-1:0]      read_data
    , output                         read_data_vld	
);
`include "user_define_h.v"
`include "user_param_h.v"

localparam BIT_TRANS = BUFF_ADDR_W;

//CSR
reg ap_start;
reg ap_ready;
reg ap_done;
reg interrupt;

reg [31:0] dram_base_addr_rd;
reg [31:0] dram_base_addr_wr;
reg [31:0] reserved_register;

// Signals for dma read  
wire ctrl_read;
wire read_done;
wire [AXI_WIDTH_AD-1:0] read_addr;
wire [AXI_WIDTH_DA-1:0] read_data;
wire                    read_data_vld;
wire [BIT_TRANS   -1:0] read_data_cnt;

// Signals for dma write
wire ctrl_write_done;
wire ctrl_write;
wire write_done;
wire indata_req_wr;
wire [BIT_TRANS   -1:0] write_data_cnt;
wire [AXI_WIDTH_AD-1:0] write_addr;
wire [AXI_WIDTH_DA-1:0] write_data;

// FIX ME
// Burst Length : DMA가 DRAM에 한 번에 요청하는 데이터의 개수 -> 3 * 3 * 4 = 36개
// BIT_TRANS : DMA가 데이터를 몇 개 날랐는지 보여주는 숫자 카운터의 자릿수 _ _ _ _
wire[BIT_TRANS   -1:0] num_trans        = 16;           // BURST_LENGTH = 16
wire[            15:0] max_req_blk_idx  = (256*256)/16; // The number of blocks
//----------------------------------------------------------------
// Control signals
//----------------------------------------------------------------
always @ (*) begin
    ap_done     = ctrl_write_done;
    ap_ready    = 1;
end
assign network_done     = interrupt;
assign network_done_led = interrupt;


always @ (posedge clk, negedge rstn) begin
    if(~rstn) begin
        ap_start <= 0;
    end
    else begin 
        if(!ap_start && i_ctrl_reg0[0])
            ap_start <= 1;
        else if (ap_done)
            ap_start <= 0;    
    end 
end

always @(posedge clk, negedge rstn) begin
    if(~rstn) begin
        interrupt <= 0;
    end
    else begin        
        if(i_ctrl_reg0[0])
            interrupt <= 0;         
        else if (ap_done)
            interrupt <= 1;                   
    end
end

// Parse the control registers
always @ (posedge clk, negedge rstn) begin
    if(~rstn) begin
        dram_base_addr_rd <= 0;
        dram_base_addr_wr <= 0;
        reserved_register <= 0; // unused 
    end
    else begin 
        if(!ap_start && i_ctrl_reg0[0]) begin 
            dram_base_addr_rd <= i_ctrl_reg1; // Base Address for READ  (Input image, Model parameters)
            dram_base_addr_wr <= i_ctrl_reg2; // Base Address for WRITE (Intermediate feature maps, Outputs)
            reserved_register <= i_ctrl_reg3; // reserved
        end 
        else if (ap_done) begin 
            dram_base_addr_rd <= 0;
            dram_base_addr_wr <= 0;
            reserved_register <= 0; 
        end 
    end 
end
//----------------------------------------------------------------
// DUTs
//----------------------------------------------------------------
// DMA Controller
axi_dma_ctrl #(.BIT_TRANS(BIT_TRANS))
u_dma_ctrl(
    .clk              (clk              )
   ,.rstn             (rstn             )
   ,.i_start          (i_ctrl_reg0[0]   )
   ,.i_base_address_rd(dram_base_addr_rd)
   ,.i_base_address_wr(dram_base_addr_wr)
   ,.i_num_trans      (num_trans        )
   ,.i_max_req_blk_idx(max_req_blk_idx  )
   // DMA Read
   ,.i_read_done      (read_done        )
   ,.o_ctrl_read      (ctrl_read        )
   ,.o_read_addr      (read_addr        )
   // DMA Write
   ,.i_indata_req_wr  (indata_req_wr    )
   ,.i_write_done     (write_done       )
   ,.o_ctrl_write     (ctrl_write       )
   ,.o_write_addr     (write_addr       )
   ,.o_write_data_cnt (write_data_cnt   )
   ,.o_ctrl_write_done(ctrl_write_done  )
);


// DMA read module
// DRAM에서 정보를 읽어오고
axi_dma_rd #(
        .BITS_TRANS(BIT_TRANS),
        .OUT_BITS_TRANS(OUT_BITS_TRANS),    
        .AXI_WIDTH_USER(1),             // Master ID
        .AXI_WIDTH_ID(4),               // ID width in bits
        .AXI_WIDTH_AD(AXI_WIDTH_AD),    // address width
        .AXI_WIDTH_DA(AXI_WIDTH_DA),    // data width
        .AXI_WIDTH_DS(AXI_WIDTH_DS)     // data strobe width
    )
u_dma_read(
    //AXI Master Interface
    //Read address channel
    .M_ARVALID	(M_ARVALID	  ),  // address/control valid handshake
    .M_ARREADY	(M_ARREADY	  ),  // Read addr ready
    .M_ARADDR	(M_ARADDR	  ),  // Address Read 
    .M_ARID		(M_ARID		  ),  // Read addr ID
    .M_ARLEN	(M_ARLEN	  ),  // Transfer length
    .M_ARSIZE	(M_ARSIZE	  ),  // Transfer width
    .M_ARBURST	(M_ARBURST	  ),  // Burst type
    .M_ARLOCK	(M_ARLOCK	  ),  // Atomic access information
    .M_ARCACHE	(M_ARCACHE	  ),  // Cachable/bufferable infor
    .M_ARPROT	(M_ARPROT	  ),  // Protection info
    .M_ARQOS	(M_ARQOS	  ),  // Quality of Service
    .M_ARREGION	(M_ARREGION	  ),  // Region signaling
    .M_ARUSER	(M_ARUSER	  ),  // User defined signal
 
    //Read data channel
    .M_RVALID	(M_RVALID	  ),  // Read data valid 
    .M_RREADY	(M_RREADY	  ),  // Read data ready (to Slave)
    .M_RDATA	(M_RDATA	  ),  // Read data bus
    .M_RLAST	(M_RLAST	  ),  // Last beat of a burst transfer
    .M_RID		(M_RID		  ),  // Read ID
    .M_RUSER	(M_RUSER	  ),  // User defined signal
    .M_RRESP	(M_RRESP	  ),  // Read response
     
    //Functional Ports
    .start_dma	(ctrl_read    ),
    .num_trans	(num_trans    ), // Number of 128-bit words transferred
    .start_addr	(read_addr    ), // iteration_num * 4 * 16 + read_address_d	
    .data_o		(read_data    ), // 이 모듈이 dram에서 불러온 데이터
    .data_vld_o	(read_data_vld), // 이 모듈이 dram에서 불러온 데이터가 맞는지 확인하는 flag 변수 : 맞으면 1
    .data_cnt_o	(read_data_cnt), // 이게 몇 번째 데이터인지 세는 cnt
    .done_o		(read_done    ),

    //Global signals
    .clk        (clk          ),
    .rstn       (rstn         )
);

/*
 * 밑 내용부터 새로 추가한 부분
 * buffer에 channel-last 방식으로 데이터를 인덱싱해서 저장해야 함
 * (이를 위해서 Firmware 수준에서 데이터를 CHANNEL-LAST 방식으로 입력해야 함)

 * 첫번째 mac을 계산하기 위해서 layer.c * layer.w * 2 + layer.w * 3 + 2 바이트의 정보를 불러와야함 (zero-padding 때문에)
 * buffer에 한번에 4바이트씩 write할 수 있음
 * read_data_cnt = (layer.c * layer.w * 2 + layer.w * 3 + 2) // 4 + 1 일 때부터 첫번째 MAC 연산이 가능
 * mac을 연산하기 위해서는 48개의 데이터가 쌓여야 함 => 12번 buffer에서 read해야함
 * read_data_cnt = (layer.c * layer.w * 2 + layer.w * 3 + 2) // 4 + 1 - 12 일 때부터 MAC에 담을 데이터를 뽑아오기
*/
    
// CPU Firmware가 reg3에 layer size를 보내준다고 가정
wire [8:0]  layer_w  = i_ctrl_reg3[8:0];     
wire [8:0]  layer_h = i_ctrl_reg3[17:9];   
wire [8:0]  layer_c = i_ctrl_reg3[26:18];

// layer_size 미리 계산하기
// + layer_h = 2^N 꼴이므로, N을 불러와서 << 연산으로 계산하는 것을 고려해보기
wire [18:0] layer_f_size = layer_width * layer_height;

wire can_start_mac;
wire [20:0] threshold_var = ((layer_w << 2) * (2 * layer_c + 3) - 2); // 위에서 적은 cnt보다 1박자 늦게 읽어오기 시작하는데, 곱셈 줄이기를 선택해서 그럼
assign can_start_read = (read_data_cnt >= threshold_var);

/*
 * 1x4x4(Byte) block을 이동시키면서 값을 불러온다
 * block_w, block_h, block_c
 * sub_h
 * sub_w = 1이기 때문에 필요 없음
 * sub_c는 필요 없다. sub_h를 지정해주면 dpram_wrapper가 알아서 channel 방향으로 4바이트를 읽어오기 때문

 * MAC이 3*4*4 인 관계로 첫번째 Convolution의 input layer의 채널은 3이지만 계산이 불편함
 * 그냥 애초에 0으로 채운 4번째 채널 레이어를 추가해서 DRAM에 저장한다고 가정
 * 나중에는 계산량을 줄이기 위해 다르게 처리할 수 있음

 * zero padding 때문에 input data가 (layer_w + 2) * (layer_h + 2) 라고 가정함
 * 블록이 세로로 4칸 -> 하위 3줄은 block_h가 위치하지 않음. 근데 padding 때문에 2만큼 커짐
 * => layer_h - 1 회 반복

 * 지금 MAC 연산기가 아래쪽 9개도 계산하므로 block_h는 2칸씩 건너뜀
 */

reg [7:0] block_h;
reg [8:0] block_w;
reg [3:0] block_c, sub_h;


reg [20:0] buffer_rd_address;
reg [20:0] block_head_address;
reg is_padding; // 현재 위치한 Cursur가 padding 위치임을 나타냄

always @(posedge clk) begin
    if (can_start_read) begin
        if (sub_h == 3) begin
            sub_h <= 0;

            if (block_c == (layer_c >> 2)) begin
                block_c <= 0;

                if (block_w == layer_w + 2) begin
                    block_w <= 0;

                    if (block_h == layer_h - 1) begin
                        block_h <= 0;
                    end else begin
                        block_h <= block_h + 2;
                        block_head_address <= block_head_address + 2 * (layer_w + 2) * layer_c;
                    end

                end else begin
                    block_w <= block_w + 1;
                    block_head_address <= block_head_address + layer_c;
                end
            end else begin
                block_c <= block_c + 1;
                block_head_address <= block_head_address + 4;
            end
            buffer_rd_address <= block_head_address;
        end else begin
            sub_h <= sub_h + 1;
            buffer_rd_address <= buffer_rd_address + (layer_w + 2) * layer_c;
        end
    end
end


reg [31:0] mac_input_data [11:0]

// dpram_4096x32(bit) = 16KB
// dma_rd가 읽어온 정보를 buffer에 저장

// 가로1 * 세로1 * 채널깊이4
// test_bench에서 channel 중심 인덱스 사용했다고 가정 
wire [15:0] count = 0
dpram_wrapper #(
    .DEPTH  (BUFF_DEPTH     ),
    .AW     (BUFF_ADDR_W    ),
    .DW     (AXI_WIDTH_DA   ))
u_data_buffer(    // a가 붙은 건 buffer에 저장할 때, b가 붙은건 buffer에서 뽑아올 때
    .clk	(clk		    ),
    .ena	(read_data_vld	), // read_data_valid : dram에서 읽어온 데이터가 타당한지 확인할 때만 buffer에 저장
	.addra	(read_data_cnt  ), // 몇 번째 데이터인지
	.wea	(read_data_vld  ), // 
	.dia	(read_data      ),  // 
    .enb   (can_start_read),      // 데이터가 찰 때까지는 0, 차면 1
    .addrb (mac_rd_addr  ),      // 아래 2번에서 계산할 가변 주소
    .dob   (mac_data_out )
);

/*
 * 필터가 width 방향으로 훑고 지나갈 때
 * mac_input_data를 1클럭에 4칸씩 미루기
    00 04 08     04 08 12
    01 05 09  => 05 09 13
    02 06 10     06 10 14
    03 07 11     07 11 15
 * 줄바꿈시 버퍼에서 12개의 값을 새로 불러오기
 */
always @(posedge clk) begin
    if (shift_en) begin // shift_en 나중에 로직 추가해야함
always @(posedge clk) begin
    if (shift_en) begin
        mac_input_data[0]  <= mac_input_data[1];
        mac_input_data[1]  <= mac_input_data[2];
        mac_input_data[2]  <= mac_input_data[3];
        mac_input_data[3]  <= mac_input_data[4];
        mac_input_data[4]  <= mac_input_data[5];
        mac_input_data[5]  <= mac_input_data[6];
        mac_input_data[6]  <= mac_input_data[7];
        mac_input_data[7]  <= mac_input_data[8];
        mac_input_data[8]  <= mac_input_data[9];
        mac_input_data[9]  <= mac_input_data[10];
        mac_input_data[10] <= mac_input_data[11];
        mac_input_data[11] <= dpram_dob;
    end
end
    end
end


// DMA write module
axi_dma_wr #(
        .BITS_TRANS(BIT_TRANS),
        .OUT_BITS_TRANS(BIT_TRANS),    
        .AXI_WIDTH_USER(1),           // Master ID
        .AXI_WIDTH_ID(4),             // ID width in bits
        .AXI_WIDTH_AD(AXI_WIDTH_AD),  // address width
        .AXI_WIDTH_DA(AXI_WIDTH_DA),  // data width
        .AXI_WIDTH_DS(AXI_WIDTH_DS)   // data strobe width
    )
u_dma_write(
    .M_AWID		(M_AWID		),  // Address ID
    .M_AWADDR	(M_AWADDR	),  // Address Write
    .M_AWLEN	(M_AWLEN	),  // Transfer length
    .M_AWSIZE	(M_AWSIZE	),  // Transfer width
    .M_AWBURST	(M_AWBURST	),  // Burst type
    .M_AWLOCK	(M_AWLOCK	),  // Atomic access information
    .M_AWCACHE	(M_AWCACHE	),  // Cachable/bufferable infor
    .M_AWPROT	(M_AWPROT	),  // Protection info
    .M_AWREGION	(M_AWREGION	),
    .M_AWQOS	(M_AWQOS	),
    .M_AWVALID	(M_AWVALID	),  // address/control valid handshake
    .M_AWREADY	(M_AWREADY	),
    .M_AWUSER   (           ),
    //Write data channel
    .M_WID		(M_WID		),  // Write ID
    .M_WDATA	(M_WDATA	),  // Write Data bus
    .M_WSTRB	(M_WSTRB	),  // Write Data byte lane strobes
    .M_WLAST	(M_WLAST	),  // Last beat of a burst transfer
    .M_WVALID	(M_WVALID	),  // Write data valid
    .M_WREADY	(M_WREADY	),  // Write data ready
    .M_WUSER    (           ),
    .M_BUSER    (           ),    
    //Write response chaDnel
    .M_BID		(M_BID		),  // buffered response ID
    .M_BRESP	(M_BRESP	),  // Buffered write response
    .M_BVALID	(M_BVALID	),  // Response info valid
    .M_BREADY	(M_BREADY	),  // Response info ready (to slave)
    //Read address channDl
    //User interface
    .start_dma	(ctrl_write     ),
    .num_trans	(num_trans      ), //Number of words transferred
    .start_addr	(write_addr     ),
    .indata		(write_data     ),
    .indata_req_o(indata_req_wr ),
    .done_o		(write_done     ), //Blk transfer done
    .fail_check (               ),
    //User signals
    .clk        (clk            ),
    .rstn       (rstn           )
);

endmodule
