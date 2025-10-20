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
// FILE NAME: hsx1_req_translator.sv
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
// PURPOSE: Translate the request from PCIe to memory operations
//
//-------------------------------------------------------------------------
// PARAMETERS:
// PARAMETER NAME   RANGE           DESCRIPTION                 DEFAULT VALUE
// DATA_WIDTH       64/128/256/512  Data width of interface     128
//-FHDR--------------------------------------------------------------------

`include "hs_ifr_global.svh"

`ifndef USE_DEFAULT_NETTYPE_WIRE
`default_nettype none
`else
`default_nettype wire
`endif

// Translate the request from PCIe to memory operations
module hsx1_req_memop_trans
import hs_ifr_misc_typedefs_pkg::*;
import hs_xus_pcie_pkg::*;
#(
    parameter int    DATA_WIDTH     = 128
)
(
    // Clock & reset
    input                     logic clk,
    input                     logic aresetn,

    // Internal CQ interface
    hsx1_cq_if.slave            int_cq_if,

    // Internal CC interface
    hsx1_cc_req_if.master       int_cc_req_if,

    // Memory operation interface
    hsx1_memop_if.master        memop_if
);

localparam          BAR_ADDR_WIDTH           = 64;

typedef logic [BAR_ADDR_WIDTH - 1:0] bar_addr_t;
typedef logic [DATA_WIDTH - 1:0]     payload_t;

// Readback for output signals
logic               int_cq_if_desc_ready;
logic               int_cq_if_payload_ready;
logic               int_cc_req_if_desc_valid;
logic               memop_if_wr_addr_req;
logic               memop_if_rd_addr_req;

// Combined signals
logic               desc_handshake;
logic               payload_handshake;
logic               cc_desc_req_handshake;
logic               last_payload;
logic               memop_wr_addr_handshake;
logic               memop_rd_addr_handshake;

// Memory operation view of the descriptor
cq_desc_mmio_atom_s desc_mm;

// Request type
tran_type_e         req_type;

// Request address
bar_addr_t          req_addr_mask;
bar_addr_t          req_addr;

// Request length
dw_length_t         req_dw_count;

// Translate FSM
typedef enum logic [2:0]
{
    TRAN_STATE_IDLE,
    TRAN_STATE_WAIT_ADDR_REQ,
    TRAN_STATE_WRITE,
    TRAN_STATE_READ,
    TRAN_STATE_ERROR
} tran_state_e;

tran_state_e        tran_state;

// Translate FSM
always_ff @(posedge clk, negedge aresetn) begin : translate_fsm
    if (!aresetn) begin
        tran_state               <= TRAN_STATE_IDLE;

        memop_if_wr_addr_req     <= '0;
        memop_if_rd_addr_req     <= '0;

        int_cc_req_if_desc_valid <= '0;
    end
    else begin
        unique case (tran_state)
            TRAN_STATE_IDLE : begin
                // If there is a new descriptor
                if (desc_handshake) begin
                    // We only accept the MemRd and MemWr requests
                    if (req_type == TRAN_TYPE_MEM_READ) begin
                        // The MemRd request has not payload, but we need to
                        // generate address for read, and produce a feedback
                        // to Completer Complete (CC) interface

                        // Start the read request
                        memop_if.rd_addr         <= req_addr;
                        memop_if.rd_len          <= req_dw_count;
                        memop_if_rd_addr_req     <= '1;

                        // Send a request to CC request interface
                        // NOTE: The adaptor will try to construct the CC descriptor from now on.
                        //       However, in most saturation, we need padding payload to construct
                        //       the 1st transaction on CC interface
                        //       (expect the 64-bit interface which need padding payload in 2nd transaction)
                        //       So we can wait the request be accepted while the AXI-Lite interface reading
                        //       (In TRAN_STATE_READ) state, and when we see the handshake is OK, we can deassert
                        //       the request.
                        send_rd_req_cc_if();

                        if (memop_if.rd_addr_ready) begin
                            // The address can be accept immediately,
                            // so we do NOT wait
                            tran_state           <= TRAN_STATE_READ;
                        end
                        else begin
                            // Go to next state to wait address request
                            // complete
                            tran_state           <= TRAN_STATE_WAIT_ADDR_REQ;
                        end
                    end
                    else if (req_type == TRAN_TYPE_MEM_WRITE) begin
                        // The MemWr request has payload(s), we need to generate
                        // address to write, and write the payload.
                        // No feedback is needed to CC interface

                        // Start the write request
                        memop_if.wr_addr         <= req_addr;
                        memop_if.wr_len          <= req_dw_count;
                        memop_if_wr_addr_req     <= '1;

                        if (memop_if.wr_addr_ready) begin
                            tran_state           <= TRAN_STATE_WRITE;
                        end
                        else begin
                            tran_state           <= TRAN_STATE_WAIT_ADDR_REQ;
                        end
                    end
                    else begin
                        // For other requests, we should generate a error
                        // Thus, we can generate a Unsupported Request (UR)
                        // to the CC interface
                        send_ur_req_cc_if();

                        tran_state               <= TRAN_STATE_ERROR;
                    end
                end
            end
            TRAN_STATE_WAIT_ADDR_REQ: begin
                // In this state, the FSM will wait until the address request
                // has been resolved, then we can send payloads / start read operations
                if (memop_wr_addr_handshake) begin
                    // We got a write address handshake
                    // The transaction must be write
                    memop_if_wr_addr_req     <= '0; // Deassert the request

                    if (!last_payload) begin
                        tran_state               <= TRAN_STATE_WRITE;
                    end
                    else begin
                        tran_state               <= TRAN_STATE_IDLE;
                    end
                end
                else if (memop_rd_addr_handshake) begin
                    // We got a read address handshake
                    // The transaction must be read
                    memop_if_rd_addr_req     <= '0; // Deassert the request

                    if (!memop_if.rd_data_last) begin
                        tran_state               <= TRAN_STATE_READ;
                    end
                    else begin
                        tran_state               <= TRAN_STATE_IDLE;
                    end
                end


                if (cc_desc_req_handshake) begin
                    // A CC descriptor requeset accepted, deassert the request
                    // NOTE: This may be never occur beacuse we need the first payload for padding
                    int_cc_req_if_desc_valid <= '0;
                end
            end
            TRAN_STATE_WRITE: begin
                if (memop_if_wr_addr_req) begin
                    // If the address request still assert, deassert it
                    memop_if_wr_addr_req     <= '0;
                end

                if (last_payload) begin
                    // If we see the last cycle of the payload, exit the write state
                    tran_state               <= TRAN_STATE_IDLE;
                end
            end
            TRAN_STATE_READ: begin
                if (memop_if_rd_addr_req) begin
                    // If the address request still assert, deassert it
                    memop_if_rd_addr_req     <= '0;
                end

                if (cc_desc_req_handshake) begin
                    // A CC descriptor requeset accepted, deassert the request
                    int_cc_req_if_desc_valid <= '0;
                end

                if (memop_if.rd_data_last) begin
                    tran_state               <= TRAN_STATE_IDLE;
                end
            end
            TRAN_STATE_ERROR: begin
                // A CC descriptor requeset accepted, deassert the request,
                // and return to IDLE state
                if (cc_desc_req_handshake) begin
                    int_cc_req_if_desc_valid <= '0;
                    tran_state               <= TRAN_STATE_IDLE;
                end
            end
            default: tran_state <= TRAN_STATE_IDLE; // Protect branch
        endcase
    end
end : translate_fsm

// Handshake to CQ interface
//  The descriptor can be accepted at TRAN_STATE_IDLE state
assign int_cq_if_desc_ready      = (tran_state == TRAN_STATE_IDLE);

// Payload forwarding
hs_dpath_skid_buffer #(
    .FULL_THROUGHPUT(BOOL_TRUE ),
    .CTRL_PIPE      (BOOL_FALSE),
    .DATA_PIPE      (BOOL_FALSE),
    .STROBE_UNIT    (8         ),
    .DATA_TYPE      (payload_t )
)
payload_skid_buffer_inst
(
    .clk       (clk                    ),
    .aresetn   (aresetn                ),
    .in_data   (int_cq_if.payload_data ),
    .in_valid  (int_cq_if.payload_valid),
    .in_last   (int_cq_if.payload_last ),
    .in_ready  (int_cq_if_payload_ready),
    .in_strobe (int_cq_if.payload_be   ),
    .out_data  (memop_if.wr_data       ),
    .out_valid (memop_if.wr_data_valid ),
    .out_last  (memop_if.wr_data_last  ),
    .out_ready (memop_if.wr_data_ready ),
    .out_strobe(memop_if.wr_data_be    )
);

// Read-back forwarding
always_comb begin : rback_forward
    memop_if.rd_data_ready      = int_cc_req_if.payload_ready;
    int_cc_req_if.payload_valid = memop_if.rd_data_valid;
    int_cc_req_if.payload_data  = memop_if.rd_data;
end : rback_forward

// Assignment of the combined signals
assign desc_handshake            = int_cq_if.desc_valid && int_cq_if_desc_ready;
assign cc_desc_req_handshake     = int_cc_req_if.desc_ready && int_cc_req_if_desc_valid;
assign memop_wr_addr_handshake   = memop_if_wr_addr_req && memop_if.wr_addr_ready;
assign memop_rd_addr_handshake   = memop_if_rd_addr_req && memop_if.rd_addr_ready;
assign payload_handshake         = int_cq_if.payload_valid && int_cq_if_payload_ready;
assign last_payload              = payload_handshake && int_cq_if.payload_last;

// Assignment of the request type / MemOp view
assign req_type                  = get_cq_desc_req_type(int_cq_if.desc);
assign desc_mm                   = cq_desc_mmio_atom_s'(int_cq_if.desc);
assign req_dw_count              = desc_mm.dword_count;

// Address produce
// We need to mask address bits by the value of BAR aperture
// For example, if BAR aperture = 12
// We can ignore the address[63:12]
// MASK = (1 << (BAR aperture)) - 1
always_comb begin : req_addr_mask_gen
    if (|desc_mm.bar_aperture) begin
        req_addr_mask = ($bits(bar_addr_t)'(1) << desc_mm.bar_aperture) - 1;
    end
    else begin
        req_addr_mask = '1; // All 1's mask
    end
end : req_addr_mask_gen

assign req_addr                  = req_addr_mask & {desc_mm.address_lsf2, 2'b00};

// Ready
assign int_cq_if.desc_ready      = int_cq_if_desc_ready;
assign int_cq_if.payload_ready   = int_cq_if_payload_ready;

// Memory operation interface request
assign memop_if.wr_addr_valid    = memop_if_wr_addr_req;
assign memop_if.rd_addr_valid    = memop_if_rd_addr_req;

// CC interface output
assign int_cc_req_if.desc_valid  = int_cc_req_if_desc_valid;

// Task for send request to CC request interface
task send_rd_req_cc_if;
    int_cc_req_if_desc_valid            <= '1;
    int_cc_req_if.desc_comp_status      <= COMP_STATUS_SUCCESS;
    int_cc_req_if.desc_completer_id     <= '0;
    int_cc_req_if.desc_lower_addr       <= get_cc_low_addr(int_cq_if.desc_be_advanced.first_be,
        desc_mm.address_lsf2[4:0]);
    int_cc_req_if.desc_byte_count       <= get_byte_count(int_cq_if.desc_be_advanced.first_be,
        int_cq_if.desc_be_advanced.last_be,
        req_dw_count);
    int_cc_req_if.desc_dword_count      <= req_dw_count;

    // Following fields are copy from CQ request
    int_cc_req_if.req_addr_type         <= desc_mm.address_type;
    int_cc_req_if.req_requester_id      <= desc_mm.requester_id;
    int_cc_req_if.req_tag               <= desc_mm.tag;
    int_cc_req_if.req_transaction_class <= desc_mm.transaction_class;
    int_cc_req_if.req_attr              <= desc_mm.attr;
endtask : send_rd_req_cc_if

task send_ur_req_cc_if;
    int_cc_req_if_desc_valid            <= '1;
    int_cc_req_if.desc_comp_status      <= COMP_STATUS_UNSUPPORTED;
    int_cc_req_if.desc_completer_id     <= '0;
    int_cc_req_if.desc_lower_addr       <= get_cc_low_addr(int_cq_if.desc_be_advanced.first_be,
        desc_mm.address_lsf2[4:0]);
    int_cc_req_if.desc_byte_count       <= '0;
    int_cc_req_if.desc_dword_count      <= '0;

    // Following fields are copy from CQ request
    int_cc_req_if.req_addr_type         <= desc_mm.address_type;
    int_cc_req_if.req_requester_id      <= desc_mm.requester_id;
    int_cc_req_if.req_tag               <= desc_mm.tag;
    int_cc_req_if.req_transaction_class <= desc_mm.transaction_class;
    int_cc_req_if.req_attr              <= desc_mm.attr;
endtask : send_ur_req_cc_if

endmodule : hsx1_req_memop_trans
