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
// FILE NAME: hsx1_cc_adaptor.sv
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
// PURPOSE: Convert internal format data request to CC interface packet
//
//-------------------------------------------------------------------------
// PARAMETERS:
// PARAMETER NAME   RANGE           DESCRIPTION                 DEFAULT VALUE
// DATA_WIDTH       64/128/256/512  Data width of interface     128
//-FHDR--------------------------------------------------------------------

`include "hs_ifr_global.svh"
`include "hs_xus_pcie_parameters.svh"

`ifndef USE_DEFAULT_NETTYPE_WIRE
`default_nettype none
`else
`default_nettype wire
`endif

// Convert internal format data request to CC interface packet
module hsx1_cc_adaptor
import hs_ifr_misc_typedefs_pkg::*;
import hs_xus_pcie_pkg::*;
#(
    parameter int DATA_WIDTH = 128
)
(
    // Clock & reset
    input                        logic clk,
    input                        logic aresetn,

    // Completer Completion (CC) interface
    hs_bus_amba_axis_if.master       cc_if,

    // Adapted CC request interface
    hsx1_cc_req_if.slave           int_cc_req_if
);

localparam       int DATA_WIDTH_DWORD         = DATA_WIDTH / `XUS_PCIE_DWORD_BIT_WIDTH;

// Padding data width after descriptor
// For 64-bit: pad data will appear at 2nd cycle, after dword[2] of descriptor, length 1 [dword]
// For other : pad data will appear at 1st cycle, after full descriptor, length DW[dword] - 3 [dword]
localparam       int PAYLOAD_PAD_DWORD        = get_num_dword_pad_cc_desc(DATA_WIDTH);
localparam       int PAYLOAD_PAD_WIDTH        = PAYLOAD_PAD_DWORD * `XUS_PCIE_DWORD_BIT_WIDTH;
localparam       int PAYLOAD_BUF_WIDTH        = DATA_WIDTH - PAYLOAD_PAD_WIDTH;

typedef logic [DATA_WIDTH - 1:0]           payload_t;
typedef logic [PAYLOAD_PAD_WIDTH - 1:0]    payload_pad_t;
typedef logic [PAYLOAD_BUF_WIDTH - 1:0]    payload_buf_t;

typedef struct packed
{
    // Descriptor construct
    comp_status_e desc_comp_status;
    pcie_dev_id_s desc_completer_id;
    logic [6:0]   desc_lower_addr;
    logic [12:0]  desc_byte_count;
    dw_length_t   desc_dword_count;

    //  Following fields are copy from CQ request
    addr_type_e   req_addr_type;
    pcie_dev_id_s req_requester_id;
    logic [7:0]   req_tag;
    logic [2:0]   req_transaction_class;
    desc_attr_s req_attr;
} desc_req_s;

// Internal signals after skid buffer
//  Before skid, combined
desc_req_s           cc_req_desc_bf_skid;
desc_req_s           cc_req_desc;
logic                cc_req_desc_ready;
logic                cc_req_desc_valid;

payload_t            cc_req_payload;
logic                cc_req_payload_ready;
logic                cc_req_payload_valid;

// Combined signals
logic                cc_req_desc_handshake;
logic                cc_req_payload_handshake;

// Descriptor parts
cc_desc_dw01_s       desc_dw01;
cc_desc_dw2_s        desc_dw2;

// Padding condition
logic                payload_pkt_mcycle;

// Payload slice for padding
payload_pad_t        payload_pad;

// Payload buffer (realign buffer)
payload_buf_t        payload_buffer;

// Data to CC interface
payload_t            data_send;

// Data length counter
dw_length_t          req_dw_len;
logic                dw_len_cnt_we;
dw_length_t          dw_len_cnt_next;
dw_length_t          dw_len_cnt;
logic                dw_len_excceed;

// FSM state
logic                desc_send_state;
logic                payload_send_state;

// Assignment of combined signals
assign cc_req_desc_handshake      = cc_req_desc_valid && cc_req_desc_ready;
assign cc_req_payload_handshake   = cc_req_payload_valid && cc_req_payload_ready;

// Descriptor receive FSM
`GENERATE_START
if (DATA_WIDTH == 64) begin : gen_desc_recv_fsm_64b
    always_ff @(posedge clk, negedge aresetn) begin : desc_recv_fsm
        if (!aresetn) begin
            desc_send_state    <= '0;
            payload_send_state <= '0;
            payload_pkt_mcycle <= '0;
            req_dw_len         <= '0;
        end
        else begin
            unique case ({payload_send_state, desc_send_state})
                2'b00: begin
                    // Initial state, send descriptor DW[1:0] to CC interface
                    if (cc_req_desc_handshake) begin
                        desc_send_state    <= '1;
                        payload_pkt_mcycle <= cc_req_desc.desc_dword_count > PAYLOAD_PAD_DWORD;
                    end
                end
                2'b01: begin
                    // Descriptor send state, send descriptor DW[2] and payload[0] to CC interface
                    if (cc_req_payload_handshake) begin
                        desc_send_state    <= '0;
                        if (payload_pkt_mcycle) begin
                            payload_send_state <= '1;
                            req_dw_len         <= cc_req_desc.desc_dword_count;
                        end
                    end
                end
                2'b10: begin
                    // Payload send state
                    if (dw_len_excceed) begin
                        payload_send_state <= '0;
                    end
                end
                2'b11: begin
                    // Invalid state
                    desc_send_state    <= '0;
                    payload_send_state <= '0;
                end
            endcase
        end
    end : desc_recv_fsm
end : gen_desc_recv_fsm_64b
else begin : gen_desc_recv_fsm_norm
    // This FSM is for DW > 64-bit, we can send the descriptor in 1 cycle.
    // However, we need to pad the first payload after the
    // descriptor. In this saturation, we need pull desc_ready to 0 until
    // the payload valid, that is desc_ready = payload_valid
    // By the manual, in DWORD alignment mode, the 1st byte of the payload
    // must be on lane n = (12 + A(low-addr) % 4) % W(byte)

    // Our AXI-Lite interface is 4-byte aligned, the mis-aligned data will
    // padding by the AXI-Lite interface automatically,
    // so we only need put the payload tighted after the descriptor.

    // The descriptor occupied 3 dwords (96-bit/12 bytes), so we can send
    // (DW / 32) - 3 dwords to CC interface in 1st cycle, and must buffer
    // the residues (3 dwords) for next.
    // DW     | 1st cycle | 2nd cycle | buffered
    //        | payload   | payload   | payload
    // -------------------------------------------
    // 64     | -         | 1         | 1
    // 128    | 1         | 4         | 3
    // 256    | 5         | 8         | 3
    // 512    | 13        | 16        | 3

    // If the payload length < padding length, we can construct a CC packed immediately,
    // and does NOT needed to enter the payload send state.
    // This should be monitor by the payload LAST signal
    always_ff @(posedge clk, negedge aresetn) begin : desc_recv_fsm
        if (!aresetn) begin
            payload_send_state <= '0;
            req_dw_len         <= '0;
        end
        else begin
            if (!payload_send_state) begin
                if (cc_req_desc_handshake) begin
                    // If the total payload length <= pad length
                    // Send a 1 cycle CC packet and do NOT enter payload send state
                    if (payload_pkt_mcycle) begin
                        payload_send_state <= '1;
                        req_dw_len         <= cc_req_desc.desc_dword_count;
                    end
                end
            end
            else begin
                if (dw_len_excceed) begin
                    payload_send_state <= '0;
                end
            end
        end
    end : desc_recv_fsm

    // DW >= 128 has NOT descriptor send state
    assign desc_send_state                  = '0;
    assign payload_pkt_mcycle               = cc_req_desc.desc_dword_count > PAYLOAD_PAD_DWORD;
end : gen_desc_recv_fsm_norm
`GENERATE_END

// Data path ready
`GENERATE_START
if (DATA_WIDTH == 64) begin : gen_dp_rdy_64b
    // Only accept descriptor when not in desc. send state & payload send state
    assign cc_req_desc_ready                = cc_if.tready && (!desc_send_state && !payload_send_state);

    // Only accept payload when in desc send state / payload send state
    assign cc_req_payload_ready             = cc_if.tready && (desc_send_state || payload_send_state);
end : gen_dp_rdy_64b
else begin : gen_dp_rdy_norm
    // For DW >= 128-bit, we only accpept the descriptor when the payload coming
    // because we need to use payload for padding
    assign cc_req_desc_ready                = cc_if.tready && (payload_send_state ? '0 : cc_req_payload_handshake);

    // And the payload path is always acceptable when CC if. is ready
    assign cc_req_payload_ready             = cc_if.tready;
end : gen_dp_rdy_norm
`GENERATE_END

// CC interface data multiplexier
`GENERATE_START
if (DATA_WIDTH == 64) begin : gen_cc_data_64b
    always_comb begin : cc_data_64b_mux
        unique case ({payload_send_state, desc_send_state})
            2'b00: data_send = desc_dw01;                     // Descriptor 1st cycle
            2'b01: data_send = {payload_pad, desc_dw2};       // Descriptor 2nd cycle + Payload (concat with LSB)
            2'b10: data_send = {payload_pad, payload_buffer}; // Payload (concat with LSB + buffer)
            2'b11: data_send = '0;                            // Invalid state
        endcase
    end : cc_data_64b_mux
end : gen_cc_data_64b
else begin : gen_cc_data_norm
    assign data_send                        = payload_send_state ?
        {payload_pad, payload_buffer} :       // Payload send: concat with LSB + buffer
        {payload_pad, desc_dw2, desc_dw01};   // 1st cycle: concat desc w/ LSB
end : gen_cc_data_norm
`GENERATE_END

// Data length counter
// This is a positive counter counts how many DWORDs transmited
// to CC interface
assign dw_len_cnt_next            = payload_send_state ? (dw_len_cnt + DATA_WIDTH_DWORD) : dw_length_t'(PAYLOAD_PAD_DWORD);
assign dw_len_cnt_we              = cc_req_payload_handshake;

hs_unit_dff_ce #(
    .RESET_VALUE('0         ),
    .DATA_TYPE  (dw_length_t)
)
dw_len_cnt_dff_inst
(
    .clk    (clk            ),
    .aresetn(aresetn        ),
    .ce     (dw_len_cnt_we  ),
    .din    (dw_len_cnt_next),
    .dout   (dw_len_cnt     )
);

assign dw_len_excceed             = dw_len_cnt_next >= req_dw_len;

// Valid signal generate
`GENERATE_START
if (DATA_WIDTH == 64) begin : gen_tvalid_64b
    always_comb begin : cc_tvalid_gen
        unique case ({payload_send_state, desc_send_state})
            2'b00: cc_if.tvalid = cc_req_desc_valid;
            2'b01: cc_if.tvalid = cc_req_payload_valid;
            2'b10: cc_if.tvalid = cc_req_payload_valid || dw_len_excceed;
            2'b11: cc_if.tvalid = '0;
        endcase
    end : cc_tvalid_gen
end : gen_tvalid_64b
else begin : gen_tvalid_norm
    assign cc_if.tvalid                     = payload_send_state ?
        (cc_req_payload_valid || dw_len_excceed) :
        (cc_req_desc_valid && cc_req_payload_valid);
end : gen_tvalid_norm
`GENERATE_END

// LAST signal generate
`GENERATE_START
if (DATA_WIDTH == 64) begin : gen_tlast_64b
    always_comb begin : cc_tlast_64b_gen
        unique case ({payload_send_state, desc_send_state})
            2'b00: cc_if.tlast = '0;
            2'b01: cc_if.tlast = !payload_pkt_mcycle;
            2'b10: cc_if.tlast = dw_len_excceed;
            2'b11: cc_if.tlast = '0;
        endcase
    end : cc_tlast_64b_gen
end : gen_tlast_64b
else begin : gen_tlast_norm
    assign cc_if.tlast                      = payload_send_state ? dw_len_excceed : !payload_pkt_mcycle;
end : gen_tlast_norm
`GENERATE_END

// Descriptor constructor
//  DW 0, 1 from request interface in ANY saturation
//  Reserved field all 0
assign desc_dw01.reserved_7       = '0;
assign desc_dw01.reserved_15_10   = '0;
assign desc_dw01.reserved_31_30   = '0;
assign desc_dw01.reserved_47      = '0;

assign desc_dw01.lower_addr       = cc_req_desc.desc_lower_addr;
assign desc_dw01.addr_type        = cc_req_desc.req_addr_type;
assign desc_dw01.byte_count       = cc_req_desc.desc_byte_count;
// No locked read completation beacuse we do NOT support locked read
assign desc_dw01.locked_read_comp = '0;
assign desc_dw01.dword_count      = cc_req_desc.desc_dword_count;
assign desc_dw01.comp_status      = cc_req_desc.desc_comp_status;
// No poisoned completation
assign desc_dw01.poisoned_comp    = '0;
assign desc_dw01.requester_id     = cc_req_desc.req_requester_id;

// For 64-bit interface, we need buffer some fields in the descriptor
// because we need 2 cycle to send the 3DW descriptor
`GENERATE_START
if (DATA_WIDTH == 64) begin : desc_need_buf_send
    cc_desc_dw2_s desc_dw2_tobuf;

    hs_unit_dff_noreset_ce #(
        .DATA_TYPE(cc_desc_dw2_s)
    )
    desc_dw2_buffer_dff_inst
    (
        .clk (clk                  ),
        .ce  (cc_req_desc_handshake), // Write to buffer when allow to handshake
        .din (desc_dw2_tobuf       ),
        .dout(desc_dw2             )
    );

    assign desc_dw2_tobuf.tag               = cc_req_desc.req_tag;
    assign desc_dw2_tobuf.completer_id      = cc_req_desc.desc_completer_id;
    // Set this bit to 0 by manual of IP (End-point)
    assign desc_dw2_tobuf.completer_id_en   = '0;
    assign desc_dw2_tobuf.transaction_class = cc_req_desc.req_transaction_class;
    assign desc_dw2_tobuf.attr              = cc_req_desc.req_attr;
    // Do NOT enable force ECRC
    assign desc_dw2_tobuf.force_ecrc        = '0;
end : desc_need_buf_send
else begin : desc_send_1cycle
    // For interface > 64-bit, we can construct the descriptor by request
    // and does not needed to buffer
    assign desc_dw2.tag                     = cc_req_desc.req_tag;
    assign desc_dw2.completer_id            = cc_req_desc.desc_completer_id;
    // Set this bit to 0 by manual of IP (End-point)
    assign desc_dw2.completer_id_en         = '0;
    assign desc_dw2.transaction_class       = cc_req_desc.req_transaction_class;
    assign desc_dw2.attr                    = cc_req_desc.req_attr;
    // Do NOT enable force ECRC
    assign desc_dw2.force_ecrc              = '0;
end : desc_send_1cycle
`GENERATE_END

// Payload buffer (for realign)
payload_buf_t        payload_to_buffer;

hs_unit_dff_noreset_ce #(
    .DATA_TYPE(payload_buf_t)
)
payload_buffer_dff_inst
(
    .clk (clk                     ),
    .ce  (cc_req_payload_handshake),
    .din (payload_to_buffer       ),
    .dout(payload_buffer          )
);

// Extract MSB data from request interface
assign payload_to_buffer          = cc_req_payload[(DATA_WIDTH - 1) -: $bits(payload_buf_t)];

// Padding slice for payload
assign payload_pad                = cc_req_payload[0 +: $bits(payload_pad_t)];

// Skid buffer for descriptor request and payload
always_comb begin : desc_bf_skid_assign
    cc_req_desc_bf_skid.desc_comp_status      = int_cc_req_if.desc_comp_status;
    cc_req_desc_bf_skid.desc_completer_id     = int_cc_req_if.desc_completer_id;
    cc_req_desc_bf_skid.desc_lower_addr       = int_cc_req_if.desc_lower_addr;
    cc_req_desc_bf_skid.desc_byte_count       = int_cc_req_if.desc_byte_count;
    cc_req_desc_bf_skid.desc_dword_count      = int_cc_req_if.desc_dword_count;
    cc_req_desc_bf_skid.req_addr_type         = int_cc_req_if.req_addr_type;
    cc_req_desc_bf_skid.req_requester_id      = int_cc_req_if.req_requester_id;
    cc_req_desc_bf_skid.req_tag               = int_cc_req_if.req_tag;
    cc_req_desc_bf_skid.req_transaction_class = int_cc_req_if.req_transaction_class;
    cc_req_desc_bf_skid.req_attr              = int_cc_req_if.req_attr;
end : desc_bf_skid_assign

hs_dpath_skid_buffer #(
    .FULL_THROUGHPUT(BOOL_TRUE        ),
    .CTRL_PIPE      (BOOL_FALSE       ),
    .DATA_PIPE      (BOOL_TRUE        ),
    .STROBE_UNIT    ($bits(desc_req_s)),
    .DATA_TYPE      (desc_req_s       )
)
desc_req_skid_buf_inst (
    .clk       (clk                     ),
    .aresetn   (aresetn                 ),
    .in_data   (cc_req_desc_bf_skid     ),
    .in_valid  (int_cc_req_if.desc_valid),
    .in_last   ('0                      ),
    .in_ready  (int_cc_req_if.desc_ready),
    .in_strobe ('0                      ),
    .out_data  (cc_req_desc             ),
    .out_valid (cc_req_desc_valid       ),
    .out_last  (                        ),
    .out_ready (cc_req_desc_ready       ),
    .out_strobe(                        )
);

hs_dpath_skid_buffer #(
    .FULL_THROUGHPUT(BOOL_TRUE       ),
    .CTRL_PIPE      (BOOL_FALSE      ),
    .DATA_PIPE      (BOOL_TRUE       ),
    .STROBE_UNIT    ($bits(payload_t)),
    .DATA_TYPE      (payload_t       )
)
payload_req_skid_buf_inst (
    .clk       (clk                        ),
    .aresetn   (aresetn                    ),
    .in_data   (int_cc_req_if.payload_data ),
    .in_valid  (int_cc_req_if.payload_valid),
    .in_last   ('0                         ),
    .in_ready  (int_cc_req_if.payload_ready),
    .in_strobe ('0                         ),
    .out_data  (cc_req_payload             ),
    .out_valid (cc_req_payload_valid       ),
    .out_last  (                           ),
    .out_ready (cc_req_payload_ready       ),
    .out_strobe(                           )
);

// CC interface data output
assign cc_if.tdata                = data_send;
// Sideband contains discontinue/parity signal, we do NOT use them
assign cc_if.tuser                = '0;
// Although the CC interface has not TKEEP signal, but it is recommended to set it to 1
assign cc_if.tkeep                = '1;
assign cc_if.tstrb                = '1;
// Other unused signals are all 0
assign cc_if.tid                  = '0;
assign cc_if.tdest                = '0;
assign cc_if.twakeup              = '0;

endmodule : hsx1_cc_adaptor