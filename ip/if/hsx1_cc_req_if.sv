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
// FILE NAME: hsx1_cc_req_if.sv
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
// PURPOSE: Internal Completer Completion request interface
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

// Internal Completer Completion request interface
interface hsx1_cc_req_if
    import hs_xus_pcie_pkg::*;
    #(
        parameter int DATA_WIDTH = 128
    )
    (
        input logic clk,
        input logic aresetn
    );

    // Descriptor construct
    logic                                      desc_valid;
    logic                                      desc_ready;
    comp_status_e                              desc_comp_status;
    pcie_dev_id_s                              desc_completer_id;
    logic             [6:0]                    desc_lower_addr;
    logic             [12:0]                   desc_byte_count;
    dw_length_t                                desc_dword_count;

    //  Following fields are copy from CQ request
    addr_type_e                                req_addr_type;
    pcie_dev_id_s                              req_requester_id;
    logic             [7:0]                    req_tag;
    logic             [2:0]                    req_transaction_class;
    desc_attr_s                                req_attr;

    // Payload path
    logic             [DATA_WIDTH - 1:0]       payload_data;
    logic                                      payload_valid;
    logic                                      payload_ready;

    // Master
    modport master
    (
        output desc_valid, desc_comp_status, desc_completer_id, desc_lower_addr,
               desc_byte_count, desc_dword_count,
               req_addr_type, req_requester_id, req_tag, req_transaction_class, req_attr,

        input  desc_ready,

        output payload_data, payload_valid,

        input  payload_ready
    );

    // Slave
    modport slave
    (

        input  desc_valid, desc_comp_status, desc_completer_id, desc_lower_addr,
               desc_byte_count, desc_dword_count,
               req_addr_type, req_requester_id, req_tag, req_transaction_class, req_attr,

        output desc_ready,

        input  payload_data, payload_valid,

        output payload_ready
    );
endinterface : hsx1_cc_req_if