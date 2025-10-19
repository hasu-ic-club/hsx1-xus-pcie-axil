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
// FILE NAME: hsx1_cq_if.sv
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
// PURPOSE: Internal Completer reQuest interface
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

// Internal Completer reQuest interface
interface hsx1_cq_if
    import hs_xus_pcie_pkg::*;
    #(
        parameter int DATA_WIDTH = 128
    )
    (
        input logic clk,
        input logic aresetn
    );

    localparam      int                          PAYLOAD_BE_WIDTH = DATA_WIDTH / 8;

    // Descriptor path
    logic                                        desc_valid;
    logic                                        desc_ready;
    pcie_4dw_t                                   desc;
    be_advanced_s                                desc_be_advanced;

    // Payload path
    logic               [DATA_WIDTH - 1:0]       payload_data;
    logic               [PAYLOAD_BE_WIDTH - 1:0] payload_be;
    logic                                        payload_valid;
    logic                                        payload_ready;
    logic                                        payload_last;

    // Master
    modport master
    (
        output desc_valid, desc, desc_be_advanced,
        input  desc_ready,

        output payload_data, payload_be, payload_valid, payload_last,
        input  payload_ready
    );

    // Slave
    modport slave
    (
        input  desc_valid, desc, desc_be_advanced,
        output desc_ready,

        input  payload_data, payload_be, payload_valid, payload_last,
        output payload_ready
    );

endinterface : hsx1_cq_if