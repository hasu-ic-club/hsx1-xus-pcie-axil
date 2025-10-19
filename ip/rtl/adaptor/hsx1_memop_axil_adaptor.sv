
//+FHDR--------------------------------------------------------------------
// Copyright (C) 2025 Hasunosora IC Design Club
// MIT License
// Permission is hereby granted, free of charge, to any person obtaining a 
// copy of this design and associated documentation files (the “Design”), 
// to deal in the Design without restriction, including without limitation 
// the rights to use, copy, modify, merge, publish, distribute, sublicense, 
// and/or sell copies of the Design, and to permit persons to whom the 
// Design is furnished to do so, subject to the following conditions:
// The above copyright notice and this permission notice shall be included 
// in all copies or substantial portions of the Design.
//
// THE DESIGN IS PROVIDED “AS IS”, WITHOUT WARRANTY OF ANY KIND, 
// EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF 
// MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. 
// IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, 
// DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, 
// TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE 
// DESIGN OR THE USE OR OTHER DEALINGS IN THE DESIGN.
//-------------------------------------------------------------------------
// FILE NAME: hsx1_memop_axil_adaptor.sv
// AUTHOR:    Onodera Tsusaki
// EMAIL:     apertureelectronic@outlook.com
//-------------------------------------------------------------------------
// RELEASE VERSION: 0.1a0
// VERSION DESCRIPTION: First Edition
//-------------------------------------------------------------------------
// RELEASES:
// VERSION    AUTHOR        RELEASE DATE  DESCRIPTION
// 0.1a0      O. Tsusaki    2025/10/3     First Edition
//-------------------------------------------------------------------------
// PURPOSE: Convert memory operations to AXI-Lite transactions
//
//-------------------------------------------------------------------------
// PARAMETERS:
// PARAMETER NAME        RANGE           DESCRIPTION                 DEFAULT VALUE
// MEMOP_REQ_DATA_WIDTH  64/128/256/512  Data width of memop. if.    128
// AXIL_DATA_WIDTH       32-1024         Data width of AXI-Lite      32
// MEMOP_REQ_ADDR_WIDTH  32-64           Address width of memop. if. 64
// AXIL_ADDR_WIDTH       32              Address width of AXI-Lite   32
//-FHDR--------------------------------------------------------------------

`include "hs_ifr_global.svh"
`include "hs_xus_pcie_parameters.svh"

`ifndef USE_DEFAULT_NETTYPE_WIRE
`default_nettype none
`else
`default_nettype wire
`endif

// Convert memory operations to AXI-Lite transactions
module hsx1_memop_axil_adaptor
import hs_xus_pcie_pkg::*;
import hs_ifr_misc_typedefs_pkg::*;
#(
    parameter int    MEMOP_REQ_DATA_WIDTH = 128,
    parameter int    AXIL_DATA_WIDTH      = 32,
    parameter int    MEMOP_REQ_ADDR_WIDTH = 64,
    parameter int    AXIL_ADDR_WIDTH      = 32
)
(
    // Clock & reset
    input                           logic clk,
    input                           logic aresetn,

    // Memory operation interface
    hsx1_memop_if.slave               memop_if,

    // AXI-Lite interface
    hs_bus_amba_axilite_if.master       axil_if
);

localparam  int   MEMOP_STRB_WIDTH       = MEMOP_REQ_DATA_WIDTH / 8;
localparam  int   AXIL_STRB_WIDTH        = AXIL_DATA_WIDTH / 8;
localparam  int   MEMOP_DWORD            = MEMOP_REQ_DATA_WIDTH / `XUS_PCIE_DWORD_BIT_WIDTH;

// Indicate how many in-flight read transactions (AW handshaked but R not completed)
// can be stored in the marker FIFO
localparam  int   ISSUE_CREDITS          = 32;

typedef logic [MEMOP_REQ_ADDR_WIDTH - 1:0] memop_req_addr_t;
typedef logic [MEMOP_STRB_WIDTH - 1:0]     memop_strb_t;
typedef logic [MEMOP_DWORD - 1:0]          memop_dw_bit_t;

typedef logic [AXIL_ADDR_WIDTH - 1:0]      axil_addr_t;
typedef logic [AXIL_STRB_WIDTH - 1:0]      axil_strb_t;
typedef logic [AXIL_DATA_WIDTH - 1:0]      axil_data_t;


// NOTE: The minimum data width of AXI-Lite interface
//       is one DWORD (32-bit)
// NOTE: REQ_DATA_WIDTH and AXIL_DATA_WIDTH must aligned with DWORD.
//       Following values are allowed:
//       32, 64, 128, 256, 512, 1024
// NOTE: When REQ_DATA_WIDTH is not equal with AXIL_DATA_WIDTH,
//       the relationship between widths must satisfy the power of 2 multiple
//       of x2, x4 or x8.
// REQ_DATA_WIDTH | Allowed AXIL_DATA_WIDTH
// ---------------------------------------------
// 64             | 32, 64, 128, 192, 256...
// 128            | 32, 64, 128, 256, 384...
// 256            | 32, 64, 128, 256, 512, 768...
// 512            | 32, 64, 128, 256, 512, 1024

// Assertions
`GENERATE_START
if (AXIL_DATA_WIDTH < 32) begin : axilite_dw_too_small
    initial $fatal(1, "Width of AXI-Lite interface (%d) is too small. Minimum value is 32-bit.", AXIL_DATA_WIDTH);
end : axilite_dw_too_small

if (AXIL_DATA_WIDTH > 1024) begin : axilite_dw_too_big
    initial $fatal(1, "Width of AXI-Lite interface (%d) is too big. Maximum value is 1024-bit.", AXIL_DATA_WIDTH);
end : axilite_dw_too_big

if (AXIL_DATA_WIDTH % 32 != 0) begin : axilite_dw_misalgin_dword
    initial $fatal(1, "Width of AXI-Lite interface (%d) misaligned with DWORD (32-bit)", AXIL_DATA_WIDTH);
end : axilite_dw_misalgin_dword

if (AXIL_DATA_WIDTH > MEMOP_REQ_DATA_WIDTH) begin
    if (AXIL_DATA_WIDTH % MEMOP_REQ_DATA_WIDTH != 0) begin
        initial $fatal(1, "DW of AXI-Lite interface (%d) must be multiple of DW of req. interface(%d).", AXIL_DATA_WIDTH, MEMOP_REQ_DATA_WIDTH);
    end
end
else if (AXIL_DATA_WIDTH < MEMOP_REQ_DATA_WIDTH) begin
    if (MEMOP_REQ_DATA_WIDTH % AXIL_DATA_WIDTH != 0) begin
        initial $fatal(1, "DW of req. interface (%d) must be multiple of DW of AXI-Lite interface(%d).", MEMOP_REQ_DATA_WIDTH, AXIL_DATA_WIDTH);
    end
end

if (MEMOP_REQ_ADDR_WIDTH > AXIL_ADDR_WIDTH) begin : req_addr_space_gt_axil
    initial $warning("Address space of req. interface is bigger than AXI-Lite's. The MSB of address will be truncated.");
end : req_addr_space_gt_axil
`GENERATE_END

// Readback signals
logic             memop_wdata_ready;
logic             axil_wvalid;
logic             axil_bready;

// AXI-Lite read channel
logic             axil_read_skid_rready;
logic             axil_read_skid_rvalid;
axil_data_t       axil_read_skid_rdata;

// Marker FIFO signals for read channel
logic             rmark_fifo_wready;
logic             rmark_fifo_wvalid;
logic             rmark_fifo_wdata;
logic             rmark_fifo_rready;
logic             rmake_fifo_rvalid;
logic             rmake_fifo_rdata;

logic             rmake_fifo_skid_rready;
logic             rmake_fifo_skid_rvalid;
logic             rmake_fifo_skid_rdata;

// Read back data receiver
logic             rback_valid;
logic             rback_ready;
axil_data_t       rback_data;
logic             rback_last;


// Address generator for AW channel
hsx1_axil_addr_gen #(
    .AXIL_DATA_WIDTH     (AXIL_DATA_WIDTH     ),
    .MEMOP_REQ_ADDR_WIDTH(MEMOP_REQ_ADDR_WIDTH),
    .AXIL_ADDR_WIDTH     (AXIL_ADDR_WIDTH     ),
    .ENABLE_MARK_FIFO    (BOOL_FALSE          )
)
axil_awchannel_addr_gen_inst
(
    .clk             (clk                   ),
    .aresetn         (aresetn               ),
    .addr_req_valid  (memop_if.wr_addr_valid),
    .addr_req        (memop_if.wr_addr      ),
    .req_op_len      (memop_if.wr_len       ),
    .addr_req_ready  (memop_if.wr_addr_ready),
    .axi_ach_valid   (axil_if.awvalid       ),
    .axi_ach_ready   (axil_if.awready       ),
    .axi_ach_addr    (axil_if.awaddr        ),
    .axi_ach_prot    (axil_if.awprot        ),
    .mark_fifo_wvalid(                      ),
    .mark_fifo_wdata (                      ),
    .mark_fifo_wready(1'b1                  )
);

// Address generate for AR channel
hsx1_axil_addr_gen #(
    .AXIL_DATA_WIDTH     (AXIL_DATA_WIDTH     ),
    .MEMOP_REQ_ADDR_WIDTH(MEMOP_REQ_ADDR_WIDTH),
    .AXIL_ADDR_WIDTH     (AXIL_ADDR_WIDTH     ),
    .ENABLE_MARK_FIFO    (BOOL_TRUE           )
)
axil_archannel_addr_gen_inst
(
    .clk             (clk                   ),
    .aresetn         (aresetn               ),
    .addr_req_valid  (memop_if.rd_addr_valid),
    .addr_req        (memop_if.rd_addr      ),
    .req_op_len      (memop_if.rd_len       ),
    .addr_req_ready  (memop_if.rd_addr_ready),
    .axi_ach_valid   (axil_if.arvalid       ),
    .axi_ach_ready   (axil_if.arready       ),
    .axi_ach_addr    (axil_if.araddr        ),
    .axi_ach_prot    (axil_if.arprot        ),
    .mark_fifo_wvalid(rmark_fifo_wvalid     ),
    .mark_fifo_wdata (rmark_fifo_wdata      ),
    .mark_fifo_wready(rmark_fifo_wready     )
);

// B channel always ready
assign axil_bready              = '1;

// Payload forward for different data width
`GENERATE_START
if (MEMOP_REQ_DATA_WIDTH > AXIL_DATA_WIDTH) begin : wreq_dw_gt_axil
    hsx1_asymm_buf_src_gt_dst
    #(
        .SRC_DATA_WIDTH(MEMOP_REQ_DATA_WIDTH),
        .DST_DATA_WIDTH(AXIL_DATA_WIDTH     )
    )
    wr_asymm_buf_inst (
        .clk      (clk                   ),
        .aresetn  (aresetn               ),
        .src_data (memop_if.wr_data      ),
        .src_strb (memop_if.wr_data_be   ),
        .src_last ('0                    ),
        .src_valid(memop_if.wr_data_valid),
        .src_ready(memop_wdata_ready     ),
        .dst_data (axil_if.wdata         ),
        .dst_strb (axil_if.wstrb         ),
        .dst_valid(axil_wvalid           ),
        .dst_last (                      ),
        .dst_ready(axil_if.wready        )
    );
end : wreq_dw_gt_axil
else if (MEMOP_REQ_DATA_WIDTH < AXIL_DATA_WIDTH) begin : wreq_dw_lt_axil
    hsx1_asymm_buf_src_lt_dst #(
        .SRC_DATA_WIDTH(MEMOP_REQ_DATA_WIDTH),
        .DST_DATA_WIDTH(AXIL_DATA_WIDTH     )
    )
    wr_asymm_buf_inst (
        .clk      (clk                    ),
        .aresetn  (aresetn                ),
        .src_data (memop_if.wr_data       ),
        .src_strb (memop_if.wr_data_be    ),
        .src_valid(memop_if.wr_data_valid ),
        .src_last (memop_if.wr_data_last  ),
        .src_ready(memop_wdata_ready      ),
        .dst_data (axil_if.wdata          ),
        .dst_strb (axil_if.wstrb          ),
        .dst_valid(axil_wvalid            ),
        .dst_ready(axil_if.wready         )
    );
end : wreq_dw_lt_axil
else begin : wreq_dw_eq_axil
    always_comb begin : wr_data_fwd
        axil_if.wdata     = memop_if.wr_data;
        axil_if.wstrb     = memop_if.wr_data_be;
        memop_wdata_ready = axil_if.wready;
    end : wr_data_fwd

    assign axil_wvalid            = memop_if.wr_data_valid;
end : wreq_dw_eq_axil
`GENERATE_END

// Read-back data forward for different data width
`GENERATE_START
if (MEMOP_REQ_DATA_WIDTH > AXIL_DATA_WIDTH) begin : rreq_dw_gt_axil
    memop_dw_bit_t dst_valid;

    hsx1_asymm_buf_src_lt_dst #(
        .SRC_DATA_WIDTH(AXIL_DATA_WIDTH     ),
        .DST_DATA_WIDTH(MEMOP_REQ_DATA_WIDTH)
    )
    rd_asymm_buf_inst (
        .clk      (clk                   ),
        .aresetn  (aresetn               ),
        .src_data (rback_data            ),
        .src_strb ('1                    ),
        .src_valid(rback_valid           ),
        .src_last (rback_last            ),
        .src_ready(rback_ready           ),
        .dst_data (memop_if.rd_data      ),
        .dst_last (memop_if.rd_data_last ),
        .dst_strb (                      ),
        .dst_valid(dst_valid             ),
        .dst_ready(memop_if.rd_data_ready)
    );

    assign memop_if.rd_data_valid = |dst_valid;
end : rreq_dw_gt_axil
else if (MEMOP_REQ_DATA_WIDTH < AXIL_DATA_WIDTH) begin : rreq_dw_lt_axil
    hsx1_asymm_buf_src_gt_dst
    #(
        .SRC_DATA_WIDTH(AXIL_DATA_WIDTH     ),
        .DST_DATA_WIDTH(MEMOP_REQ_DATA_WIDTH)
    )
    rd_asymm_buf_inst (
        .clk      (clk                   ),
        .aresetn  (aresetn               ),
        .src_data (rback_data            ),
        .src_last (rback_last            ),
        .src_strb ('1                    ),
        .src_valid(rback_valid           ),
        .src_ready(rback_ready           ),
        .dst_data (memop_if.rd_data      ),
        .dst_last (memop_if.rd_data_last ),
        .dst_strb (                      ),
        .dst_valid(memop_if.rd_data_valid),
        .dst_ready(memop_if.rd_data_ready)
    );
end : rreq_dw_lt_axil
else begin : rreq_dw_eq_axil
    assign memop_if.rd_data       = rback_data;
    assign memop_if.rd_data_last  = rback_last;
    assign memop_if.rd_data_valid = rback_valid;
    assign rback_ready            = memop_if.rd_data_ready;
end : rreq_dw_eq_axil
`GENERATE_END

// Combination for AXI-Lite read channel and mark FIFO
// We can get a data only both have data in same time
assign axil_read_skid_rready    = rmake_fifo_skid_rvalid && rback_ready;
assign rmake_fifo_skid_rready   = axil_read_skid_rvalid && rback_ready;
assign rback_valid              = axil_read_skid_rvalid && rmake_fifo_rvalid;
assign rback_last               = rmake_fifo_skid_rdata;
assign rback_data               = axil_read_skid_rdata;

// Marker FIFO for read transactions
hs_fifo_sfifo #(
    .FIFO_DEPTH      (ISSUE_CREDITS),
    .EN_LAST_SIGNAL  (BOOL_FALSE   ),
    .EN_PACKET_MODE  (BOOL_FALSE   ),
    .EN_DROP_PACKET  (BOOL_FALSE   ),
    .EN_PEEK_MODE    (BOOL_FALSE   ),
    .EN_OUTPUT_REG   (BOOL_FALSE   ),
    .DATA_TYPE       (logic        )
)
rmark_fifo_inst
(
    .clk          (clk              ),
    .aresetn      (aresetn          ),
    .wvalid       (rmark_fifo_wvalid),
    .wready       (rmark_fifo_wready),
    .wdata        (rmark_fifo_wdata ),
    .wlast        ('0               ),
    .wdrop        ('0               ),
    .walmost_full (                 ),
    .rready       (rmark_fifo_rready),
    .rvalid       (rmake_fifo_rvalid),
    .rdata        (rmake_fifo_rdata ),
    .rlast        (                 ),
    .rpeek        ('0               ),
    .ralmost_empty(                 ),
    .level        (                 )
);

// Skid buffers for AXI-Lite read channel and marker FIFO
hs_dpath_skid_buffer #(
    .FULL_THROUGHPUT(BOOL_TRUE         ),
    .CTRL_PIPE      (BOOL_FALSE        ),
    .DATA_PIPE      (BOOL_FALSE        ),
    .STROBE_UNIT    ($bits(axil_data_t)),
    .DATA_TYPE      (axil_data_t       )
)
axil_rch_skid_buffer (
    .clk       (clk                  ),
    .aresetn   (aresetn              ),
    .in_data   (axil_if.rdata        ),
    .in_valid  (axil_if.rvalid       ),
    .in_last   ('0                   ),
    .in_ready  (axil_if.rready       ),
    .in_strobe ('0                   ),
    .out_data  (axil_read_skid_rdata ),
    .out_valid (axil_read_skid_rvalid),
    .out_last  (                     ),
    .out_ready (axil_read_skid_rready),
    .out_strobe(                     )
);

hs_dpath_skid_buffer #(
    .FULL_THROUGHPUT(BOOL_TRUE ),
    .CTRL_PIPE      (BOOL_FALSE),
    .DATA_PIPE      (BOOL_FALSE),
    .STROBE_UNIT    (1         ),
    .DATA_TYPE      (logic     )
)
mark_fifo_skid_buffer (
    .clk       (clk                   ),
    .aresetn   (aresetn               ),
    .in_data   (rmake_fifo_rdata      ),
    .in_valid  (rmake_fifo_rvalid     ),
    .in_last   ('0                    ),
    .in_ready  (rmark_fifo_rready     ),
    .in_strobe ('0                    ),
    .out_data  (rmake_fifo_skid_rdata ),
    .out_valid (rmake_fifo_skid_rvalid),
    .out_last  (                      ),
    .out_ready (rmake_fifo_skid_rready),
    .out_strobe(                      )
);

// Output
assign memop_if.wr_data_ready   = memop_wdata_ready;
assign axil_if.wvalid           = axil_wvalid;
assign axil_if.bready           = axil_bready;

endmodule : hsx1_memop_axil_adaptor
