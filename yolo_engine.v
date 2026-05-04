//----------------------------------------------------------------+
// Project: Deep Learning Hardware Design Contest
// Module: yolo_engine
// Description:
//   AXI read -> streaming 3x3 convolution -> output buffer -> AXI write
//----------------------------------------------------------------+
module yolo_engine #(
    parameter AXI_WIDTH_AD = 32,
    parameter AXI_WIDTH_ID = 4,
    parameter AXI_WIDTH_DA = 32,
    parameter AXI_WIDTH_DS = AXI_WIDTH_DA/8,
    parameter OUT_BITS_TRANS = 18,
    parameter WBUF_AW = 9,
    parameter WBUF_DW = 8*3*3*16,
    parameter WBUF_DS = WBUF_DW/8,
    parameter MEM_BASE_ADDR = 'h8000_0000,
    parameter MEM_DATA_BASE_ADDR = 4096
)(
      input                          clk
    , input                          rstn

    , input [31:0] i_ctrl_reg0
    , input [31:0] i_ctrl_reg1
    , input [31:0] i_ctrl_reg2
    , input [31:0] i_ctrl_reg3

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

    , output                         network_done
    , output                         network_done_led
    , output [AXI_WIDTH_DA-1:0]      read_data
    , output                         read_data_vld
);

`include "user_define_h.v"
`include "user_param_h.v"

localparam BIT_TRANS       = OUT_BITS_TRANS;
localparam FRAME_PIXELS    = IFM_WIDTH * IFM_HEIGHT;
localparam FRAME_ADDR_W    = $clog2(FRAME_PIXELS);
localparam [BIT_TRANS-1:0] NUM_TRANS_FRAME = FRAME_PIXELS;

localparam ST_IDLE        = 3'd0;
localparam ST_CLEAR       = 3'd1;
localparam ST_READ_START  = 3'd2;
localparam ST_READ_WAIT   = 3'd3;
localparam ST_WRITE_START = 3'd4;
localparam ST_WRITE_WAIT  = 3'd5;
localparam ST_DONE        = 3'd6;

reg [2:0] cstate;
reg [2:0] nstate;

reg ap_start;
wire ap_done  = (cstate == ST_DONE);
wire ap_ready = (cstate == ST_IDLE);

reg interrupt;
reg [31:0] dram_base_addr_rd;
reg [31:0] dram_base_addr_wr;
reg [31:0] reserved_register;

reg ctrl_read;
wire read_done;
wire [BIT_TRANS-1:0] read_data_cnt;

reg ctrl_write;
wire write_done;
wire indata_req_wr;
reg [BIT_TRANS-1:0] write_data_cnt;
wire [AXI_WIDTH_DA-1:0] write_data;

reg conv_start;
wire conv_done;
wire conv_out_vld;
wire [FRAME_ADDR_W-1:0] conv_out_addr;
wire [31:0] conv_out_data;

reg read_phase_done;
reg conv_phase_done;
reg [FRAME_ADDR_W-1:0] clear_cnt;

wire clear_last = (clear_cnt == FRAME_PIXELS-1);

assign network_done     = interrupt;
assign network_done_led = interrupt;

always @(posedge clk or negedge rstn) begin
    if (!rstn)
        cstate <= ST_IDLE;
    else
        cstate <= nstate;
end

always @(*) begin
    ctrl_read  = 1'b0;
    ctrl_write = 1'b0;
    conv_start = 1'b0;
    nstate = cstate;

    case (cstate)
        ST_IDLE: begin
            if (ap_start)
                nstate = ST_CLEAR;
        end
        ST_CLEAR: begin
            if (clear_last)
                nstate = ST_READ_START;
        end
        ST_READ_START: begin
            ctrl_read  = 1'b1;
            conv_start = 1'b1;
            nstate = ST_READ_WAIT;
        end
        ST_READ_WAIT: begin
            if (read_phase_done && conv_phase_done)
                nstate = ST_WRITE_START;
        end
        ST_WRITE_START: begin
            ctrl_write = 1'b1;
            nstate = ST_WRITE_WAIT;
        end
        ST_WRITE_WAIT: begin
            if (write_done)
                nstate = ST_DONE;
        end
        ST_DONE: begin
            nstate = ST_IDLE;
        end
        default: begin
            nstate = ST_IDLE;
        end
    endcase
end

always @(posedge clk or negedge rstn) begin
    if (!rstn) begin
        ap_start <= 1'b0;
    end
    else begin
        if (!ap_start && i_ctrl_reg0[0])
            ap_start <= 1'b1;
        else if (ap_done)
            ap_start <= 1'b0;
    end
end

always @(posedge clk or negedge rstn) begin
    if (!rstn) begin
        interrupt <= 1'b0;
    end
    else begin
        if (i_ctrl_reg0[0])
            interrupt <= 1'b0;
        else if (ap_done)
            interrupt <= 1'b1;
    end
end

always @(posedge clk or negedge rstn) begin
    if (!rstn) begin
        dram_base_addr_rd <= 32'd0;
        dram_base_addr_wr <= 32'd0;
        reserved_register <= 32'd0;
    end
    else begin
        if (!ap_start && i_ctrl_reg0[0]) begin
            dram_base_addr_rd <= i_ctrl_reg1;
            dram_base_addr_wr <= i_ctrl_reg2;
            reserved_register <= i_ctrl_reg3;
        end
        else if (ap_done) begin
            dram_base_addr_rd <= 32'd0;
            dram_base_addr_wr <= 32'd0;
            reserved_register <= 32'd0;
        end
    end
end

always @(posedge clk or negedge rstn) begin
    if (!rstn) begin
        read_phase_done <= 1'b0;
        conv_phase_done <= 1'b0;
    end
    else begin
        if (cstate == ST_READ_START) begin
            read_phase_done <= 1'b0;
            conv_phase_done <= 1'b0;
        end
        else begin
            if (read_done)
                read_phase_done <= 1'b1;
            if (conv_done)
                conv_phase_done <= 1'b1;
        end
    end
end

always @(posedge clk or negedge rstn) begin
    if (!rstn) begin
        clear_cnt <= 0;
    end
    else if (cstate == ST_CLEAR) begin
        if (!clear_last)
            clear_cnt <= clear_cnt + 1'b1;
    end
    else begin
        clear_cnt <= 0;
    end
end

always @(posedge clk or negedge rstn) begin
    if (!rstn) begin
        write_data_cnt <= 0;
    end
    else begin
        if (ctrl_write)
            write_data_cnt <= 0;
        else if (indata_req_wr) begin
            if (write_data_cnt == NUM_TRANS_FRAME - 1'b1)
                write_data_cnt <= 0;
            else
                write_data_cnt <= write_data_cnt + 1'b1;
        end
    end
end

axi_dma_rd #(
    .BITS_TRANS(BIT_TRANS),
    .OUT_BITS_TRANS(OUT_BITS_TRANS),
    .AXI_WIDTH_USER(1),
    .AXI_WIDTH_ID(AXI_WIDTH_ID),
    .AXI_WIDTH_AD(AXI_WIDTH_AD),
    .AXI_WIDTH_DA(AXI_WIDTH_DA),
    .AXI_WIDTH_DS(AXI_WIDTH_DS)
) u_dma_read (
    .M_ARVALID (M_ARVALID),
    .M_ARREADY (M_ARREADY),
    .M_ARADDR  (M_ARADDR),
    .M_ARID    (M_ARID),
    .M_ARLEN   (M_ARLEN),
    .M_ARSIZE  (M_ARSIZE),
    .M_ARBURST (M_ARBURST),
    .M_ARLOCK  (M_ARLOCK),
    .M_ARCACHE (M_ARCACHE),
    .M_ARPROT  (M_ARPROT),
    .M_ARQOS   (M_ARQOS),
    .M_ARREGION(M_ARREGION),
    .M_ARUSER  (M_ARUSER),
    .M_RVALID  (M_RVALID),
    .M_RREADY  (M_RREADY),
    .M_RDATA   (M_RDATA),
    .M_RLAST   (M_RLAST),
    .M_RID     (M_RID),
    .M_RUSER   (M_RUSER),
    .M_RRESP   (M_RRESP),
    .start_dma (ctrl_read),
    .num_trans (NUM_TRANS_FRAME),
    .start_addr(dram_base_addr_rd),
    .data_o    (read_data),
    .data_vld_o(read_data_vld),
    .data_cnt_o(read_data_cnt),
    .done_o    (read_done),
    .clk       (clk),
    .rstn      (rstn)
);

yolo_conv_core #(
    .IFM_WIDTH    (IFM_WIDTH),
    .IFM_HEIGHT   (IFM_HEIGHT),
    .IFM_CHANNEL  (IFM_CHANNEL),
    .OUT_CHANNEL  (No),
    .FX           (Fx),
    .FY           (Fy),
    .WGT_DATA_SIZE(WGT_DATA_SIZE),
    .WGT_FILE     (WGT_FILE),
    .OUT_ADDR_W   (FRAME_ADDR_W)
) u_yolo_conv_core (
    .clk      (clk),
    .rstn     (rstn),
    .start    (conv_start),
    .out_group(reserved_register[1:0]),
    .in_vld   (read_data_vld),
    .in_data  (read_data),
    .out_vld  (conv_out_vld),
    .out_addr (conv_out_addr),
    .out_data (conv_out_data),
    .done     (conv_done)
);

wire outbuf_we = (cstate == ST_CLEAR) || conv_out_vld;
wire [FRAME_ADDR_W-1:0] outbuf_waddr = (cstate == ST_CLEAR) ? clear_cnt : conv_out_addr;
wire [AXI_WIDTH_DA-1:0] outbuf_wdata = (cstate == ST_CLEAR) ? {AXI_WIDTH_DA{1'b0}} : conv_out_data;

dpram_wrapper #(
    .DEPTH(FRAME_PIXELS),
    .AW   (FRAME_ADDR_W),
    .DW   (AXI_WIDTH_DA)
) u_output_buffer (
    .clk  (clk),
    .ena  (outbuf_we),
    .addra(outbuf_waddr),
    .wea  (outbuf_we),
    .dia  (outbuf_wdata),
    .enb  (1'b1),
    .addrb(write_data_cnt[FRAME_ADDR_W-1:0]),
    .dob  (write_data)
);

axi_dma_wr #(
    .BITS_TRANS(BIT_TRANS),
    .OUT_BITS_TRANS(BIT_TRANS),
    .AXI_WIDTH_USER(1),
    .AXI_WIDTH_ID(AXI_WIDTH_ID),
    .AXI_WIDTH_AD(AXI_WIDTH_AD),
    .AXI_WIDTH_DA(AXI_WIDTH_DA),
    .AXI_WIDTH_DS(AXI_WIDTH_DS)
) u_dma_write (
    .M_AWVALID (M_AWVALID),
    .M_AWREADY (M_AWREADY),
    .M_AWADDR  (M_AWADDR),
    .M_AWID    (M_AWID),
    .M_AWLEN   (M_AWLEN),
    .M_AWSIZE  (M_AWSIZE),
    .M_AWBURST (M_AWBURST),
    .M_AWLOCK  (M_AWLOCK),
    .M_AWCACHE (M_AWCACHE),
    .M_AWPROT  (M_AWPROT),
    .M_AWQOS   (M_AWQOS),
    .M_AWREGION(M_AWREGION),
    .M_AWUSER  (M_AWUSER),
    .M_WVALID  (M_WVALID),
    .M_WREADY  (M_WREADY),
    .M_WDATA   (M_WDATA),
    .M_WSTRB   (M_WSTRB),
    .M_WLAST   (M_WLAST),
    .M_WID     (M_WID),
    .M_WUSER   (M_WUSER),
    .M_BVALID  (M_BVALID),
    .M_BREADY  (M_BREADY),
    .M_BRESP   (M_BRESP),
    .M_BID     (M_BID),
    .M_BUSER   (M_BUSER),
    .start_dma (ctrl_write),
    .done_o    (write_done),
    .num_trans (NUM_TRANS_FRAME),
    .start_addr(dram_base_addr_wr),
    .indata    (write_data),
    .indata_req_o(indata_req_wr),
    .fail_check(),
    .clk       (clk),
    .rstn      (rstn)
);

endmodule
