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
// FILE NAME: hsx1_cq_adaptor.sv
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
// PURPOSE: Convert data packet on CQ interface to internal format
//
//-------------------------------------------------------------------------
// PARAMETERS:
// PARAMETER NAME      RANGE           DESCRIPTION                 DEFAULT VALUE
// DATA_WIDTH          64/128/256/512  Data width of CQ interface  128
//-FHDR--------------------------------------------------------------------

`include "hs_ifr_global.svh"
`include "hs_xus_pcie_parameters.svh"

`ifndef USE_DEFAULT_NETTYPE_WIRE
`default_nettype none
`else
`default_nettype wire
`endif

// Convert data packet on CQ interface to internal format
module hsx1_cq_adaptor
import hs_ifr_misc_typedefs_pkg::*;
import hs_xus_pcie_pkg::*;
#(
    parameter int DATA_WIDTH = 128
)
(
    // Clock & reset
    input                       logic clk,
    input                       logic aresetn,


    // Completer reQuest (CQ) interface
    hs_bus_amba_axis_if.slave       cq_if,


    // Adapted CQ interface
    hsx1_cq_if.master             apd_cq_if
);

localparam           int CQ_SIDE_WIDTH               = get_cq_sideband_width(DATA_WIDTH);
localparam           int PAYLOAD_BE_WIDTH            = DATA_WIDTH / 8;

typedef logic [DATA_WIDTH - 1:0]       payload_t;
typedef logic [PAYLOAD_BE_WIDTH - 1:0] payload_be_t;

typedef struct packed
{
    be_advanced_s be_advanced;
    pcie_4dw_t    desc;
} desc_sideband_info_e;

// Readback for output signals
logic                    cq_if_tready;

// Combintional signals
cq_sideband_s            cq_sideband;
logic                    cq_handshake;
logic                    cq_sop_valid;

// Descriptor extractor
//  Register to indicate the data in descriptor is valid
logic                    desc_valid;

//  Combined descriptor
pcie_4dw_t               desc;
be_advanced_s            be_advanced;
desc_sideband_info_e     desc_sideband_info;

// Descriptor skid buffer signals
logic                    desc_skid_ready;
logic                    desc_skid_out_valid;
logic                    desc_skid_out_ready;
desc_sideband_info_e     desc_sideband_info_skid_out;
pcie_4dw_t               desc_skid_out;
be_advanced_s            be_advanced_skid_out;

// Payload interface
logic                    payload_last;
logic                    payload_valid;
payload_t                payload_data;
payload_be_t             payload_be;

// Payload skid buffer signals
logic                    payload_skid_ready;
logic                    payload_skid_out_valid;
logic                    payload_skid_out_ready;
payload_t                payload_skid_out;
payload_be_t             payload_be_skid_out;
logic                    payload_last_skid_out;

// CQ sideband assignment
`GENERATE_START
if (CQ_SIDE_WIDTH == `XUS_PCIE_CQ_TUSER_WIDTH_DWLEQ_256) begin : use_std_cq_sb
    assign cq_sideband                 = cq_sideband_s'(cq_if.tuser);
end : use_std_cq_sb
else begin : use_long_cq_sb
    // TODO: Long CQ sideband
    assign cq_sideband                 = cq_sideband_s'(0);
end : use_long_cq_sb
`GENERATE_END

// Combined signals
assign cq_handshake                    = cq_if.tvalid && cq_if_tready;
assign cq_sop_valid                    = cq_handshake && cq_sideband.sop;

// Descriptor extractor
`GENERATE_START
if (DATA_WIDTH == 64) begin : gen_desc_ext_2phase_fsm

    //  Registers to store the descriptor
    //  For 64-bit interface, we should use a register to store the
    //  partial descriptor we saw in 1st cycle
    pcie_4dw_lsb_t desc_lsb;
    pcie_4dw_msb_t desc_msb;
    logic          desc_lsb_we;

    be_advanced_s  be_advanced_to_buf;

    // FSM
    logic          desc_extract_stage;

    // A FSM to control the 2-phase extraction
    hs_unit_dff_ce #(
        .RESET_VALUE(1'b0 ),
        .DATA_TYPE  (logic)
    )
    desc_extract_fsm_dff_inst
    (
        .clk    (clk               ),
        .aresetn(aresetn           ),
        .ce     (cq_handshake      ), // When handshaking
        // If this is the 1st cycle, FSM enter state 1 that
        // we can continue extract data next cycle
        // Or, we make the FSM return to state 0
        .din    (cq_sideband.sop   ),
        .dout   (desc_extract_stage)
    );

    always_comb begin : desc_extract
        if (cq_sop_valid) begin
            // The descriptor not valid now
            // We need to store the LSB of descriptor first
            desc_lsb_we = '1;
            desc_valid  = '0;
        end
        else if (cq_handshake && desc_extract_stage) begin
            // 2nd stage of extract
            // Now the descriptor is valid
            desc_lsb_we = '0;
            desc_valid  = '1;
        end
        else begin
            desc_lsb_we = '0;
            desc_valid  = '0;
        end
    end : desc_extract


    // The register instance for store the LSB data of descriptor
    // NOTE: This register do NOT need reset
    hs_unit_dff_noreset_ce #(
        .DATA_TYPE(pcie_4dw_lsb_t)
    )
    desc_lsb_dff_inst
    (
        .clk (clk                                    ),
        .ce  (desc_lsb_we                            ),
        .din (cq_if.tdata[0 +: $bits(pcie_4dw_lsb_t)]),
        .dout(desc_lsb                               )
    );

    // The register to save some fields in sideband signal in 1st cycle
    // We happen to be writing descriptor LSB to buffer in 1st cycle,
    // so we can borrow the WE signal for it
    assign be_advanced_to_buf.first_be = cq_sideband.first_be;
    assign be_advanced_to_buf.last_be  = cq_sideband.last_be;

    hs_unit_dff_noreset_ce #(
        .DATA_TYPE(be_advanced_s)
    )
    be_advanced_buf_dff_inst
    (
        .clk (clk               ),
        .ce  (desc_lsb_we       ),
        .din (be_advanced_to_buf),
        .dout(be_advanced       )
    );

    // The MSB of descriptor will be extracted from LSB of data lanes on 2nd cycle
    assign desc_msb                    = cq_if.tdata[0 +: $bits(pcie_4dw_msb_t)];

    // Data combine
    assign desc                        = {desc_msb, desc_lsb};
end : gen_desc_ext_2phase_fsm
else begin : gen_desc_ext_direct
    always_comb begin : desc_extract
        if (cq_sop_valid) begin
            // The descriptor valid immediately
            desc_valid = '1;
        end
        else begin
            desc_valid = '0;
        end
    end : desc_extract

    // The descriptor always can be extracted from LSB of data lanes
    assign desc                        = cq_if.tdata[0 +: $bits(pcie_4dw_t)];
    assign be_advanced.first_be        = cq_sideband.first_be;
    assign be_advanced.last_be         = cq_sideband.last_be;
end : gen_desc_ext_direct
`GENERATE_END

// Descriptor handshake pipe (skid buffer)
assign desc_sideband_info.desc         = desc;
assign desc_sideband_info.be_advanced  = be_advanced;

hs_dpath_skid_buffer #(
    .FULL_THROUGHPUT(BOOL_TRUE                  ),
    .CTRL_PIPE      (BOOL_FALSE                 ),
    .DATA_PIPE      (BOOL_TRUE                  ),
    .STROBE_UNIT    ($bits(desc_sideband_info_e)),
    .DATA_TYPE      (desc_sideband_info_e       )
)
desc_skid_buf_inst (
    .clk       (clk                        ),
    .aresetn   (aresetn                    ),
    .in_data   (desc_sideband_info         ),
    .in_valid  (desc_valid                 ),
    .in_last   ('0                         ),
    .in_ready  (desc_skid_ready            ),
    .in_strobe ('0                         ),
    .out_data  (desc_sideband_info_skid_out),
    .out_valid (desc_skid_out_valid        ),
    .out_last  (                           ),
    .out_ready (desc_skid_out_ready        ),
    .out_strobe(                           )
);

assign desc_skid_out                   = desc_sideband_info_skid_out.desc;
assign be_advanced_skid_out            = desc_sideband_info_skid_out.be_advanced;


// Payload adaptor
// For 64-bit/128-bit interface, the payload should aligned to the 0 lane
// of TDATA. For >128-bit, due to the descriptor only have 4 dword (128-bit),
// the first dword payload is not aligned to the 0 lane.
//  DATA_WIDTH   1st cycle align lane  1st cycle DWORD
//  256-bit      4 dw / 128-b          4
//  512-bit      4 dw / 128-b          12
// So, if the payload length (Dword count, DC) <= 4 under 256-bit
// we can transfer the full payload in 1st cycle.
// For 512-bit, if DC <= 12, we can transfer the full payload in 1st cycle.
// These 2 saturation does not needed to register the payload for align
// For other saturations, we need to register the payload for align.
// The BE in sideband also need to be stored for align.

`GENERATE_START
if ((DATA_WIDTH == 64) || (DATA_WIDTH == 128)) begin : gen_payload_direct
    // If the DATA_WIDTH <= Length of Descriptor, we can get payload aligned to lane 0
    // So we can transfer them directly
    if (DATA_WIDTH == 64) begin : gen_payload_aft_2clk
        logic sop_on_last_handshake;                          // Indicate the SOP is asserted on last cycle (now is 2nd cycle)
        logic aft2_cycle;                                     // Indicate we passed 2nd cycle

        hs_unit_dff_ce #(
            .RESET_VALUE(1'b0 ),
            .DATA_TYPE  (logic)
        )
        sop_recorder_dff_inst
        (
            .clk    (clk                  ),
            .aresetn(aresetn              ),
            .ce     (cq_handshake         ),
            .din    (cq_sideband.sop      ),
            .dout   (sop_on_last_handshake)
        );

        assign aft2_cycle       = !cq_sideband.sop && !sop_on_last_handshake;
        assign payload_valid    = aft2_cycle && cq_handshake;
        assign payload_data     = cq_if.tdata;
        assign payload_be       = cq_sideband.byte_en[0 +: $bits(payload_be_t)];
    end : gen_payload_aft_2clk
    else begin : gen_payload_aft_1clk
        logic aft1_cycle;                                     // Indicate we passed 1st cycle

        assign aft1_cycle       = !cq_sideband.sop;           // No SOP means not 1st cycle
        assign payload_valid    = aft1_cycle && cq_handshake; // If valid handshake after 1st cycle, the payload valid
        assign payload_data     = cq_if.tdata;
        assign payload_be       = cq_sideband.byte_en[0 +: $bits(payload_be_t)];
    end : gen_payload_aft_1clk
end : gen_payload_direct
else begin : gen_payload_reg_n_tran
    localparam NOT_ALGIEND_WIDTH       = DATA_WIDTH - $bits(pcie_4dw_t);
    localparam NOT_ALIGNED_BE_WIDTH    = NOT_ALGIEND_WIDTH / 8;
    localparam DESC_USED_BE            = $bits(pcie_4dw_t) / 8;

    // These 2 parameter is the width of LSB data to concat with
    // registered realign data (as MSB)
    localparam CONCAT_LSB_WIDTH        = $bits(pcie_4dw_t);
    localparam CONCAT_LSB_BE_WIDTH     = DESC_USED_BE;

    typedef logic [NOT_ALGIEND_WIDTH - 1:0]    payload_residue_t;
    typedef logic [NOT_ALIGNED_BE_WIDTH - 1:0] be_residue_t;
    typedef logic [CONCAT_LSB_WIDTH - 1:0]     cct_lsb_payload_t;
    typedef logic [CONCAT_LSB_BE_WIDTH - 1:0]  cct_lsb_be_t;

    typedef struct packed
    {
        payload_residue_t payload;
        be_residue_t      byte_enable;
    } realign_data_s;

    logic aft1_cycle;                                                // Indicate we passed 1st cycle

    realign_data_s    realign_data;
    realign_data_s    realign_data_reg;

    cct_lsb_payload_t cct_lsb_payload;
    cct_lsb_be_t      cct_lsb_be;

    // Extract of not aligned data
    assign realign_data.payload        = cq_if.tdata[$bits(pcie_4dw_t) +: $bits(payload_residue_t)];
    assign realign_data.byte_enable    = cq_sideband.byte_en[DESC_USED_BE +: $bits(be_residue_t)];

    // Extract of LSB data to concat (as MSB)
    assign cct_lsb_payload             = cq_if.tdata[0 +: $bits(cct_lsb_payload_t)];
    assign cct_lsb_be                  = cq_sideband.byte_en[0 +: $bits(cct_lsb_be_t)];

    // Realign register
    hs_unit_dff_noreset_ce #(
        .DATA_TYPE(realign_data_s)
    )
    realign_reg_dff_inst (
        .clk (clk             ),
        .ce  (cq_handshake    ),
        .din (realign_data    ),
        .dout(realign_data_reg)
    );

    // Re-align the data (concat)
    assign payload_data                = {cct_lsb_payload, realign_data_reg.payload};
    assign payload_be                  = {cct_lsb_be, realign_data_reg.byte_enable};

    // Due to the re-align, the data will be valid after 1 cycle
    assign aft1_cycle                  = !cq_sideband.sop;           // No SOP means not 1st cycle
    assign payload_valid               = aft1_cycle && cq_handshake; // If valid handshake after 1st cycle, the payload valid
end : gen_payload_reg_n_tran
`GENERATE_END

assign payload_last                    = cq_if.tlast;

// Payload skid buffer
hs_dpath_skid_buffer #(
    .FULL_THROUGHPUT(BOOL_TRUE      ),
    .CTRL_PIPE      (BOOL_FALSE     ),
    .DATA_PIPE      (BOOL_TRUE      ),
    .STROBE_UNIT    (8              ),
    .DATA_TYPE      (payload_t      )
)
payload_skid_buf_inst
(
    .clk       (clk                   ),
    .aresetn   (aresetn               ),
    .in_data   (payload_data          ),
    .in_valid  (payload_valid         ),
    .in_last   (payload_last          ),
    .in_ready  (payload_skid_ready    ),
    .in_strobe (payload_be            ),
    .out_data  (payload_skid_out      ),
    .out_valid (payload_skid_out_valid),
    .out_last  (payload_last_skid_out ),
    .out_ready (payload_skid_out_ready),
    .out_strobe(payload_be_skid_out   )
);

// Adapted CQ interface
assign apd_cq_if.desc                  = desc_skid_out;
assign apd_cq_if.desc_be_advanced      = be_advanced_skid_out;
assign apd_cq_if.desc_valid            = desc_skid_out_valid;
assign desc_skid_out_ready             = apd_cq_if.desc_ready;

assign apd_cq_if.payload_data          = payload_skid_out;
assign apd_cq_if.payload_be            = payload_be_skid_out;
assign apd_cq_if.payload_last          = payload_last_skid_out;
assign apd_cq_if.payload_valid         = payload_skid_out_valid;
assign payload_skid_out_ready          = apd_cq_if.payload_ready;

// CQ ready signal
// If descriptor FIFO and payload FIFO are both not full, we can accept data
assign cq_if_tready                    = desc_skid_ready && payload_skid_ready;
assign cq_if.tready                    = cq_if_tready;

endmodule : hsx1_cq_adaptor
