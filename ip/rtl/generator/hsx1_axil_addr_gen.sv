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
// FILE NAME: hsx1_axil_addr_gen.sv
// AUTHOR:    Onodera Tsusaki
// EMAIL:     apertureelectronic@outlook.com
//-------------------------------------------------------------------------
// RELEASE VERSION: 0.1a0
// VERSION DESCRIPTION: First Edition
//-------------------------------------------------------------------------
// RELEASES:
// VERSION    AUTHOR        RELEASE DATE  DESCRIPTION
// 0.1a0      O. Tsusaki    2025/10/7     First Edition
//-------------------------------------------------------------------------
// PURPOSE: Address series generator for AXI-Lite interface
//
//-------------------------------------------------------------------------
// PARAMETERS:
// PARAMETER NAME      RANGE       DESCRIPTION                 DEFAULT VALUE
// N/A
//-FHDR--------------------------------------------------------------------

`include "hs_ifr_global.svh"
`include "hs_xus_pcie_parameters.svh"

`ifndef USE_DEFAULT_NETTYPE_WIRE
`default_nettype none
`else
`default_nettype wire
`endif

// Address series generator for AXI-Lite interface
module hsx1_axil_addr_gen
import hs_xus_pcie_pkg::*;
import hs_ifr_misc_typedefs_pkg::*;
#(
    parameter int    AXIL_DATA_WIDTH      = 32,
    parameter int    MEMOP_REQ_ADDR_WIDTH = 64,
    parameter int    AXIL_ADDR_WIDTH      = 32,
    parameter bool_e ENABLE_MARK_FIFO     = BOOL_TRUE
)
(

    // Clock & reset
    input  logic                                    clk,
    input  logic                                    aresetn,

    // Request
    input  logic                                    addr_req_valid,
    input  logic       [MEMOP_REQ_ADDR_WIDTH - 1:0] addr_req,
    input  dw_length_t                              req_op_len,
    output logic                                    addr_req_ready,

    // AXI-Lite address channel (AW/AR)
    output logic                                    axi_ach_valid,
    input  logic                                    axi_ach_ready,
    output logic       [AXIL_ADDR_WIDTH - 1:0]      axi_ach_addr,
    output logic       [2:0]                        axi_ach_prot,

    // Last marker FIFO control for read transaction
    output logic                                    mark_fifo_wvalid,
    output logic                                    mark_fifo_wdata,
    input  logic                                    mark_fifo_wready
);


localparam  int  AXIL_DWORD        = AXIL_DATA_WIDTH / `XUS_PCIE_DWORD_BIT_WIDTH;

typedef logic [AXIL_ADDR_WIDTH - 1:0]      axil_addr_t;

// Readback signals
logic            ach_valid;
logic            mk_fifo_valid;

// Combine signals
logic            ach_handshake;
logic            req_len_gt_axidw;

// Truncated address
axil_addr_t      addr_req_trun;

// FSM
logic            addr_gen_state;
logic            last_op;

// Address register / write length register
logic            addr_len_reg_we;
axil_addr_t      addr_reg;
axil_addr_t      addr_reg_next;
dw_length_t      len_reg_next;
dw_length_t      len_reg;

// Assignment of combine signals
assign ach_handshake     = ach_valid && axi_ach_ready;
assign req_len_gt_axidw  = req_op_len > AXIL_DWORD;

// Address truncate
if (MEMOP_REQ_ADDR_WIDTH > AXIL_ADDR_WIDTH) begin : addr_need_truncate
    assign addr_req_trun        = addr_req[AXIL_ADDR_WIDTH - 1:0];
end  : addr_need_truncate
else begin : addr_need_padding
    assign addr_req_trun        = AXIL_ADDR_WIDTH'(addr_req);
end : addr_need_padding
`GENERATE_END

// This channel will get request of read/write memory,
// and generate the real write request to AXI-Lite interface
// The AXI-Lite interface does not support burst
// operations. So for multiple payloads, we need to generate
// multiple read/write request with increased address.
// We should record the address when there is a new request
// from MemOp interface.
// For different width of data, we should use different procedure
// to send read/write request to AXI-Lite interface.
// 1. REQ_DATA_WIDTH == AXIL_DATA_WIDTH : Send 1 read/write req. for 1 payload cycle
// 2. REQ_DATA_WIDTH >  AXIL_DATA_WIDTH : Send multiple read/write req.s for 1 payload cycle
// 3. REQ_DATA_WIDTH <  AXIL_DATA_WIDTH : Combine multiple payload for 1 read/write req.

// When we receive a new address request, we can start a AX handshake immediately,
// use the address in the request. Simultaneously, we need to record the address into
// the address register for address generate.
// Check the length of the request: If LEN_DW <= AXIL_DW, means we only need generate
// one transaction.
// If LEN_DW > AXIL_DW, means we need more than 1 transaction. We need to generate
// address for different transaction. The address increased by AXIL_DW.
// Each transaction we can reduce recorded LEN_DW by AXIL_DW for count.
always_ff @(posedge clk, negedge aresetn) begin : addr_gen_fsm
    if (!aresetn) begin
        addr_gen_state <= '0;
    end
    else begin
        if (!addr_gen_state) begin
            if (ach_handshake) begin
                // When AX channel handshake occurred
                // NOTE: In this state, the handshake on MemOp if. will pass through
                //       to AXI-Lite if.
                // Check if the LEN_DW > AXIL_DW
                if (req_len_gt_axidw) begin
                    addr_gen_state <= '1;
                end
            end
        end
        else begin
            if (last_op && ach_handshake) begin
                // If last write's response handshake occurred
                // then exit the address generate state
                addr_gen_state <= '0;
            end
        end
    end
end : addr_gen_fsm

// Request address ready
`GENERATE_START
if (ENABLE_MARK_FIFO == BOOL_TRUE) begin : req_wait_mark_fifo
    assign addr_req_ready       = addr_gen_state ? '0 : mark_fifo_wready && axi_ach_ready;
end : req_wait_mark_fifo
else begin : req_no_mark_fifo
//  When in address generate state, we do not receive new write address
    assign addr_req_ready       = addr_gen_state ? '0 : axi_ach_ready;
end : req_no_mark_fifo
`GENERATE_END

// AX channel valid mux
`GENERATE_START
if (ENABLE_MARK_FIFO == BOOL_TRUE) begin : ach_wait_mark_fifo
    // We must wait for the mark FIFO has any space to write
    assign ach_valid            = addr_gen_state ? mark_fifo_wready : addr_req_valid && mark_fifo_wready;
end : ach_wait_mark_fifo
else begin : ach_no_mark_fifo
    assign ach_valid            = addr_gen_state ? '1 : addr_req_valid;
end : ach_no_mark_fifo
`GENERATE_END

// AxPROT always NONSECURE
assign axi_ach_prot      = '0;

// Last transaction determine
assign last_op           = (len_reg_next <= AXIL_DWORD);

// Mark FIFO for read transactions
// Each address transaction will write the corresponding LAST signal
// to the FIFO. In read channel side, user can read from the FIFO and
// know which data is the LAST of the packet
`GENERATE_START
if (ENABLE_MARK_FIFO == BOOL_TRUE) begin : gen_mark_fifo_last
    assign mark_fifo_wdata      = last_op;       // Write the corresponding LAST signal
    assign mk_fifo_valid        = ach_handshake; // Write marker FIFO for each address transaction
end : gen_mark_fifo_last
else begin : gen_no_mark_fifo_last
    assign mark_fifo_wdata      = '0;
    assign mk_fifo_valid        = '0;
end : gen_no_mark_fifo_last
`GENERATE_END

// Address / write length register
always_comb begin : addr_reg_ctrl
    if ((!addr_gen_state) && ach_handshake) begin
        addr_reg_next   = addr_req_trun;
        len_reg_next    = req_op_len;

        if (req_len_gt_axidw) begin
            addr_len_reg_we = '1;
        end
        else begin
            addr_len_reg_we = '0;
        end
    end
    else begin
        addr_len_reg_we = ach_handshake;
        addr_reg_next   = addr_reg + {AXIL_DWORD, 2'b00};
        len_reg_next    = len_reg - AXIL_DWORD;
    end
end : addr_reg_ctrl

// Address output
assign axi_ach_addr     = addr_gen_state ? addr_reg_next : addr_req_trun;

// Address and length register
hs_unit_dff_noreset_ce #(
    .DATA_TYPE(axil_addr_t)
)
addr_reg_dff_inst
(
    .clk (clk            ),
    .ce  (addr_len_reg_we),
    .din (addr_reg_next  ),
    .dout(addr_reg       )
);

hs_unit_dff_noreset_ce #(
    .DATA_TYPE(dw_length_t)
)
len_reg_dff_inst
(
    .clk (clk            ),
    .ce  (addr_len_reg_we),
    .din (len_reg_next   ),
    .dout(len_reg        )
);

// Output
assign axi_ach_valid     = ach_valid;

`GENERATE_START
if (ENABLE_MARK_FIFO == BOOL_TRUE) begin : en_mark_fifo
    assign mark_fifo_wvalid     = mk_fifo_valid;
end : en_mark_fifo
else begin : dis_mark_fifo
    assign mark_fifo_wvalid     = '0;
end : dis_mark_fifo
`GENERATE_END

endmodule : hsx1_axil_addr_gen
