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
// FILE NAME: hsx1_memop_if.sv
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
// PURPOSE: Interface to exchange memory operations
//
//-------------------------------------------------------------------------
// PARAMETERS:
// PARAMETER NAME      RANGE       DESCRIPTION                 DEFAULT VALUE
// N/A
//-FHDR--------------------------------------------------------------------

`include "hs_ifr_global.svh"

`ifndef USE_DEFAULT_NETTYPE_WIRE
`default_nettype none
`else
`default_nettype wire
`endif

// Interface to exchange memory operations
interface hsx1_memop_if
    #(
        parameter int DATA_WIDTH = 128,
        parameter int LEN_WIDTH  = 11,
        parameter int ADDR_WIDTH = 64
    )
    (
        input logic clk,
        input logic aresetn
    );

    localparam                       DATA_BE_WIDTH = DATA_WIDTH / 8;

    logic      [ADDR_WIDTH - 1:0]    wr_addr;
    logic      [LEN_WIDTH - 1:0]     wr_len;
    logic                            wr_addr_valid;
    logic                            wr_addr_ready;
    
    logic      [DATA_WIDTH - 1:0]    wr_data;
    logic      [DATA_BE_WIDTH - 1:0] wr_data_be;
    logic                            wr_data_last;
    logic                            wr_data_valid;
    logic                            wr_data_ready;
    
    logic      [ADDR_WIDTH - 1:0]    rd_addr;
    logic      [LEN_WIDTH - 1:0]     rd_len;
    logic                            rd_addr_valid;
    logic                            rd_addr_ready;

    logic      [DATA_WIDTH - 1:0]    rd_data;
    logic                            rd_data_last;
    logic                            rd_data_valid;
    logic                            rd_data_ready;

    // Master
    modport master
    (
        output wr_addr_valid, wr_addr, wr_len,
        input  wr_addr_ready,

        output wr_data_valid, wr_data, wr_data_be, wr_data_last,
        input  wr_data_ready,

        output rd_addr_valid, rd_addr, rd_len,
        input  rd_addr_ready,

        input  rd_data_valid, rd_data, rd_data_last,
        output rd_data_ready
    );

    // Slave
    modport slave
    (
        input  wr_addr_valid, wr_addr, wr_len,
        output wr_addr_ready,

        input  wr_data_valid, wr_data, wr_data_be, wr_data_last,
        output wr_data_ready,

        input  rd_addr_valid, rd_addr, rd_len,
        output rd_addr_ready,

        output rd_data_valid, rd_data, rd_data_last,
        input  rd_data_ready
    );
endinterface : hsx1_memop_if