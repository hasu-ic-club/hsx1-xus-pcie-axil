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
// FILE NAME: hs_xus_pcie_parameters.sv
// AUTHOR:    Onodera Tsusaki
// EMAIL:     apertureelectronic@outlook.com
//-------------------------------------------------------------------------
// RELEASE VERSION: 0.1a0
// VERSION DESCRIPTION: First Edition
//-------------------------------------------------------------------------
// RELEASES:
// VERSION    AUTHOR        RELEASE DATE  DESCRIPTION
// 0.1a0      O. Tsusaki    2025年10月2日     First Edition
//-------------------------------------------------------------------------
// PURPOSE: Common parameters for Xilinx UltraScale+ PCIe Integrate Block
//
//-------------------------------------------------------------------------
// PARAMETERS:
// PARAMETER NAME      RANGE       DESCRIPTION                 DEFAULT VALUE
// N/A
//-FHDR--------------------------------------------------------------------


`ifndef HS_XUS_PCIE_PARAMETERS_SVH
`define HS_XUS_PCIE_PARAMETERS_SVH

// The TUSER field width of Completer reQuest (CQ) AXI-Stream interface
// when the data width of CQ interface <= 256-bit (64/128/256)
`define XUS_PCIE_CQ_TUSER_WIDTH_DWLEQ_256 88

// The TUSER field width of Completer reQuest (CQ) AXI-Stream interface
// when the data width of CQ interface == 512-bit
`define XUS_PCIE_CQ_TUSER_WIDTH_DWEQ_512  183


// The TUSER field width of Completer Complete (CC) AXI-Stream interface
// when the data width of CC interface <= 256-bit (64/128/256)
`define XUS_PCIE_CC_TUSER_WIDTH_DWLEQ_256 33

// The TUSER field width of Completer Complete (CC) AXI-Stream interface
// when the data width of CC interface == 512-bit
`define XUS_PCIE_CC_TUSER_WIDTH_DWEQ_512  81

// Maximum width of address
`define XUS_PCIE_ADDR_WIDTH   64

// Maxilum DWORD length width
`define XUS_PCIE_DW_LEN_WIDTH 11

// Standard defination
`define XUS_PCIE_DWORD_BIT_WIDTH 32

`endif // HS_XUS_PCIE_PARAMETERS_SVH
