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
// FILE NAME: hsx1_top.sv
// AUTHOR:    Onodera Tsusaki
// EMAIL:     apertureelectronic@outlook.com
//-------------------------------------------------------------------------
// RELEASE VERSION: 0.1a0
// VERSION DESCRIPTION: First Edition
//-------------------------------------------------------------------------
// RELEASES:
// VERSION    AUTHOR        RELEASE DATE  DESCRIPTION
// 0.1a0      O. Tsusaki    2025/10/2     First Edition
//-------------------------------------------------------------------------
// PURPOSE: Top-entity of PCIe to AXI-Lite adaptor for Xilinx UltraScale+ series FPGAs
//
//-------------------------------------------------------------------------
// PARAMETERS:
// PARAMETER NAME       RANGE           DESCRIPTION                    DEFAULT VALUE
// PCIE_AXIS_DATA_WIDTH 64/128/256/512  Data width of CQ/CC interface  128
// AXIL_ADDR_WIDTH      32-96           AXI-Lite address width         32
// AXIL_DATA_WIDTH      32-1024         AXI-Lite data width            32
//-FHDR--------------------------------------------------------------------

`include "hs_ifr_global.svh"
`include "hs_xus_pcie_parameters.svh"

`ifndef USE_DEFAULT_NETTYPE_WIRE
`default_nettype none
`else
`default_nettype wire
`endif

// Top-entity of PCIe to AXI-Lite adaptor for Xilinx UltraScale+ series FPGAs
module hsx1_top
import hs_xus_pcie_pkg::*;
import hs_ifr_misc_typedefs_pkg::*;
#(
    parameter int    PCIE_AXIS_DATA_WIDTH = 128,
    parameter int    AXIL_ADDR_WIDTH      = 32,
    parameter int    AXIL_DATA_WIDTH      = 32
)
(
    // Clock & reset
    input                           logic           clk,
    input                           logic           aresetn,

    // Completer reQuest (CQ) interface
    hs_bus_amba_axis_if.slave                     cq_if,

    // Flow control singal for CQ
    output                          cq_np_req_e     cq_np_req,
    input                           cq_np_req_cnt_t cq_np_req_count,

    // Completer Complete (CC) interface
    hs_bus_amba_axis_if.master                    cc_if,

    // AXI-Lite interface
    hs_bus_amba_axilite_if.master                 m_axilite_if
);

localparam int CQ_NP_REQ_THRESHOLD = 30;

// Assertions
`GENERATE_START
if (!is_data_width_valid(PCIE_AXIS_DATA_WIDTH)) begin : assert_data_width
    initial $fatal(1, "Invalid PCIe AXI-Stream data width (%d), valid is 128, 256 and 512", PCIE_AXIS_DATA_WIDTH);
end : assert_data_width
`GENERATE_END

// Interfaces
hsx1_cq_if #(
    .DATA_WIDTH(PCIE_AXIS_DATA_WIDTH)
) int_cq_if(clk, aresetn);

hsx1_memop_if #(
    .DATA_WIDTH(PCIE_AXIS_DATA_WIDTH),
    .LEN_WIDTH ($bits(dw_length_t)  ),
    .ADDR_WIDTH(`XUS_PCIE_ADDR_WIDTH)
) memop_if(clk, aresetn);

hsx1_cc_req_if #(
    .DATA_WIDTH(PCIE_AXIS_DATA_WIDTH)
) int_cc_req_if(clk, aresetn);

// CQ interface adaptor
hsx1_cq_adaptor #(
    .DATA_WIDTH(PCIE_AXIS_DATA_WIDTH)
)
cq_adaptor_inst
(
    .clk      (clk             ),
    .aresetn  (aresetn         ),
    .cq_if    (cq_if           ),
    .apd_cq_if(int_cq_if.master)
);

// Translator from CQ interface to memory operation interface
hsx1_req_memop_trans #(
    .DATA_WIDTH(PCIE_AXIS_DATA_WIDTH)
)
req_memop_trans_inst
(
    .clk          (clk                 ),
    .aresetn      (aresetn             ),
    .int_cq_if    (int_cq_if.slave     ),
    .int_cc_req_if(int_cc_req_if.master),
    .memop_if     (memop_if.master     )
);

// Memory operation ineterface to AXI-Lite transaction adaptor
hsx1_memop_axil_adaptor #(
    .MEMOP_REQ_DATA_WIDTH(PCIE_AXIS_DATA_WIDTH),
    .AXIL_DATA_WIDTH     (AXIL_DATA_WIDTH     ),
    .MEMOP_REQ_ADDR_WIDTH(64                  ),
    .AXIL_ADDR_WIDTH     (AXIL_ADDR_WIDTH     )
)
memop_axil_adp_inst
(
    .clk     (clk           ),
    .aresetn (aresetn       ),
    .memop_if(memop_if.slave),
    .axil_if (m_axilite_if  )
);

// CC interface adaptor
hsx1_cc_adaptor #(
    .DATA_WIDTH(PCIE_AXIS_DATA_WIDTH)
)
cc_adaptor_inst
(
    .clk          (clk                ),
    .aresetn      (aresetn            ),
    .cc_if        (cc_if              ),
    .int_cc_req_if(int_cc_req_if.slave)
);

// Simple non-posted request flow control
always_ff @(posedge clk, negedge aresetn) begin : np_req_simple
    if (!aresetn) begin
        cq_np_req <= CQ_NP_REQ_NOCHANGE;
    end
    else begin
        cq_np_req <= (cq_np_req_count < CQ_NP_REQ_THRESHOLD) ? CQ_NP_REQ_INCREASE : CQ_NP_REQ_NOCHANGE;
    end
end : np_req_simple

endmodule : hsx1_top
