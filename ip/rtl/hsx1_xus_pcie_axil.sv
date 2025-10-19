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
// FILE NAME: hsx1_xus_pcie_axil.sv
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
// PURPOSE: Wrapper of PCIe to AXI-Lite adaptor for Xilinx UltraScale+ series FPGAs
//
//-------------------------------------------------------------------------
// PARAMETERS:
// PARAMETER NAME       RANGE           DESCRIPTION                    DEFAULT VALUE
// PCIE_AXIS_DATA_WIDTH 64/128/256/512  Data width of CQ/CC interface  128
// AXIL_ADDR_WIDTH      32-96           AXI-Lite address width         32
// AXIL_DATA_WIDTH      32-1024         AXI-Lite data width            32
//-FHDR--------------------------------------------------------------------

`include "hs_ifr_global.svh"

`ifndef USE_DEFAULT_NETTYPE_WIRE
`default_nettype none
`else
`default_nettype wire
`endif

// Wrapper of PCIe to AXI-Lite adaptor for Xilinx UltraScale+ series FPGAs
module hsx1_xus_pcie_axil
import hs_xus_pcie_pkg::*;
import hs_ifr_misc_typedefs_pkg::*;
#(
    parameter int    PCIE_AXIS_DATA_WIDTH = 128,
    `LP_MODULE int PCIE_CQ_SIDE_WIDTH   = get_cq_sideband_width(PCIE_AXIS_DATA_WIDTH),
    `LP_MODULE int PCIE_CC_SIDE_WIDTH   = get_cc_sideband_width(PCIE_AXIS_DATA_WIDTH),
    `LP_MODULE int PCIE_AXIS_KEEP_WIDTH = PCIE_AXIS_DATA_WIDTH / 32,

    parameter int    AXIL_ADDR_WIDTH      = 32,
    parameter int    AXIL_DATA_WIDTH      = 32,

    `LP_MODULE int AXIL_STRB_WIDTH      = AXIL_DATA_WIDTH / 8
)
(
    // Clock
    // NOTE: The clock is the usr_clock of PCIe Integrated Block
    input  logic                              clk,

    // Reset
    // NOTE: User can select one of these reset for logic reset
    //       For tight coupled w/ PCIe Integrated Block, user can
    //       use the synchronous reset 'user_reset'. However,
    //       this reset will be converted to asynchronous reset in
    //       the internal logic. Once user wants to use only one of
    //       these reset, they should hold the other unused one
    //       is de-asserted status.
    input  logic                              aresetn,
    input  logic                              user_reset,

    // As a master AXI-Lite interface, the IP use only CQ/CC interface
    // Interface to PCIe Integrated Block
    // The IP only receive the request from PCIe and do the transaction
    // on the AXI-Lite interface

    // Completer reQuest (CQ) interface (Slave)
    input  logic                              s_axis_pcie_cq_tvalid,
    output logic                              s_axis_pcie_cq_tready,
    input  logic [PCIE_AXIS_DATA_WIDTH - 1:0] s_axis_pcie_cq_tdata,
    input  logic                              s_axis_pcie_cq_tlast,
    input  logic [PCIE_AXIS_KEEP_WIDTH - 1:0] s_axis_pcie_cq_tkeep,
    input  logic [PCIE_CQ_SIDE_WIDTH - 1:0]   s_axis_pcie_cq_tuser,

    // Flow control singal for CQ
    output logic [1:0]                        pcie_cq_np_req,
    input  logic [5:0]                        pcie_cq_np_req_count,

    // Completer Complete (CC) interface (Master)
    output logic                              m_axis_pcie_cc_tvalid,
    input  logic [3:0]                        m_axis_pcie_cc_tready,
    output logic [PCIE_AXIS_DATA_WIDTH - 1:0] m_axis_pcie_cc_tdata,
    output logic                              m_axis_pcie_cc_tlast,
    output logic [PCIE_AXIS_KEEP_WIDTH - 1:0] m_axis_pcie_cc_tkeep,
    output logic [PCIE_CC_SIDE_WIDTH - 1:0]   m_axis_pcie_cc_tuser,

    // AXI-lite interface (Master)
    //  - Write request channel
    output logic                              m_axilite_awvalid,
    input  logic                              m_axilite_awready,
    output logic [AXIL_ADDR_WIDTH - 1:0]      m_axilite_awaddr,
    output logic [2:0]                        m_axilite_awprot,

    //  - Write channel
    output logic                              m_axilite_wvalid,
    input  logic                              m_axilite_wready,
    output logic [AXIL_DATA_WIDTH - 1:0]      m_axilite_wdata,
    output logic [AXIL_STRB_WIDTH - 1:0]      m_axilite_wstrb,

    //  - Write response channel
    input  logic                              m_axilite_bvalid,
    output logic                              m_axilite_bready,
    input  logic [1:0]                        m_axilite_bresp,

    //  - Read request channel
    output logic                              m_axilite_arvalid,
    input  logic                              m_axilite_arready,
    output logic [AXIL_ADDR_WIDTH - 1:0]      m_axilite_araddr,
    output logic [2:0]                        m_axilite_arprot,

    //  - Read channel
    input  logic                              m_axilite_rvalid,
    output logic                              m_axilite_rready,
    input  logic [AXIL_DATA_WIDTH - 1:0]      m_axilite_rdata,
    input  logic [1:0]                        m_axilite_rresp
);


logic aresetn_int;

// Interface package for CQ/CC interface
hs_bus_amba_axis_if #(
    .TDATA_WIDTH(PCIE_AXIS_DATA_WIDTH),
    .TUSER_WIDTH(PCIE_CQ_SIDE_WIDTH  ),
    .TKEEP_WIDTH(PCIE_AXIS_KEEP_WIDTH)
)
cq_if
(
    .aclk   (clk        ),
    .aresetn(aresetn_int)
);

hs_bus_amba_axis_if#(
    .TDATA_WIDTH(PCIE_AXIS_DATA_WIDTH),
    .TUSER_WIDTH(PCIE_CQ_SIDE_WIDTH  ),
    .TKEEP_WIDTH(PCIE_AXIS_KEEP_WIDTH)
)
cc_if
(
    .aclk   (clk        ),
    .aresetn(aresetn_int)
);

// Interface package for AXI-lite master interface
hs_bus_amba_axilite_if#(
    .ADDR_WIDTH     (AXIL_ADDR_WIDTH),
    .DATA_WIDTH     (AXIL_DATA_WIDTH),
    .BRESP_WIDTH    (2              ),
    .RRESP_WIDTH    (2              )
)
axilite_if
(
    .aclk   (clk        ),
    .aresetn(aresetn_int)
);


// Merge the reset signal
assign aresetn_int = aresetn && (!user_reset);

// Interface <-> wire signal adaptor
hs_bus_amba_axis_w2mif #(
    .TDATA_WIDTH(PCIE_AXIS_DATA_WIDTH),
    .TUSER_WIDTH(PCIE_CQ_SIDE_WIDTH  ),
    .TKEEP_WIDTH(PCIE_AXIS_KEEP_WIDTH)
)
cq_if_adaptor_inst
(
    .s_axis_tvalid (s_axis_pcie_cq_tvalid),
    .s_axis_tready (s_axis_pcie_cq_tready),
    .s_axis_tdata  (s_axis_pcie_cq_tdata ),
    .s_axis_tstrb  ('0                   ),
    .s_axis_tkeep  (s_axis_pcie_cq_tkeep ),
    .s_axis_tlast  (s_axis_pcie_cq_tlast ),
    .s_axis_tid    ('0                   ),
    .s_axis_tdest  ('0                   ),
    .s_axis_tuser  (s_axis_pcie_cq_tuser ),
    .s_axis_twakeup('0                   ),
    .m_axis_if     (cq_if.master         )
);

hs_bus_amba_axis_w2sif #(
    .TDATA_WIDTH(PCIE_AXIS_DATA_WIDTH),
    .TUSER_WIDTH(PCIE_CC_SIDE_WIDTH  ),
    .TKEEP_WIDTH(PCIE_AXIS_KEEP_WIDTH)
)
cc_if_adaptor_inst
(
    .m_axis_tvalid (m_axis_pcie_cc_tvalid   ),
    .m_axis_tready (m_axis_pcie_cc_tready[0]),
    .m_axis_tdata  (m_axis_pcie_cc_tdata    ),
    .m_axis_tstrb  (                        ),
    .m_axis_tkeep  (m_axis_pcie_cc_tkeep    ),
    .m_axis_tlast  (m_axis_pcie_cc_tlast    ),
    .m_axis_tid    (                        ),
    .m_axis_tdest  (                        ),
    .m_axis_tuser  (m_axis_pcie_cc_tuser    ),
    .m_axis_twakeup(                        ),
    .s_axis_if     (cc_if.slave             )
);

hs_bus_amba_axilite_w2sif
#(
    .ADDR_WIDTH     (AXIL_ADDR_WIDTH),
    .DATA_WIDTH     (AXIL_DATA_WIDTH),
    .BRESP_WIDTH    (2              ),
    .RRESP_WIDTH    (2              )
)
m_axilite_adaptor_inst
(
    .m_axilite_awready   (m_axilite_awready    ),
    .m_axilite_awvalid   (m_axilite_awvalid    ),
    .m_axilite_awid      (                     ),
    .m_axilite_awaddr    (m_axilite_awaddr     ),
    .m_axilite_awsize    (                     ),
    .m_axilite_awprot    (m_axilite_awprot     ),
    .m_axilite_awtrace   (                     ),
    .m_axilite_awsubsysid(                     ),
    .m_axilite_awidunq   (                     ),
    .m_axilite_wvalid    (m_axilite_wvalid     ),
    .m_axilite_wready    (m_axilite_wready     ),
    .m_axilite_wdata     (m_axilite_wdata      ),
    .m_axilite_wstrb     (m_axilite_wstrb      ),
    .m_axilite_wuser     (                     ),
    .m_axilite_wpoison   (                     ),
    .m_axilite_wtrace    (                     ),
    .m_axilite_bvalid    (m_axilite_bvalid     ),
    .m_axilite_bready    (m_axilite_bready     ),
    .m_axilite_bid       ('0                   ),
    .m_axilite_bidunq    ('0                   ),
    .m_axilite_bresp     (m_axilite_bresp      ),
    .m_axilite_buser     ('0                   ),
    .m_axilite_btrace    ('0                   ),
    .m_axilite_arvalid   (m_axilite_arvalid    ),
    .m_axilite_arready   (m_axilite_arready    ),
    .m_axilite_arid      (                     ),
    .m_axilite_araddr    (m_axilite_araddr     ),
    .m_axilite_arsize    (                     ),
    .m_axilite_arprot    (m_axilite_arprot[2:0]),
    .m_axilite_aruser    (                     ),
    .m_axilite_artrace   (                     ),
    .m_axilite_arsubsysid(                     ),
    .m_axilite_aridunq   (                     ),
    .m_axilite_rvalid    (m_axilite_rvalid     ),
    .m_axilite_rready    (m_axilite_rready     ),
    .m_axilite_rid       ('0                   ),
    .m_axilite_ridunq    ('0                   ),
    .m_axilite_rdata     (m_axilite_rdata      ),
    .m_axilite_rresp     (m_axilite_rresp      ),
    .m_axilite_ruser     ('0                   ),
    .m_axilite_rpoison   ('0                   ),
    .m_axilite_rtrace    ('0                   ),
    .s_axilite_if        (axilite_if.slave     )
);

// Real top entity
hsx1_top #(
    .PCIE_AXIS_DATA_WIDTH(PCIE_AXIS_DATA_WIDTH),
    .AXIL_ADDR_WIDTH     (AXIL_ADDR_WIDTH     ),
    .AXIL_DATA_WIDTH     (AXIL_DATA_WIDTH     )
)
top_inst
(
    .clk            (clk                 ),
    .aresetn        (aresetn_int         ),
    .cq_if          (cq_if.slave         ),
    .cq_np_req      (pcie_cq_np_req      ),
    .cq_np_req_count(pcie_cq_np_req_count),
    .cc_if          (cc_if.master        ),
    .m_axilite_if   (axilite_if.master   )
);


endmodule : hsx1_xus_pcie_axil
