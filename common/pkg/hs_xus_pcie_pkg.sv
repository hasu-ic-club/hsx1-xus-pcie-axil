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
// FILE NAME: hs_xus_pcie_pkg.sv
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
// PURPOSE: Package for Xilinx UltraScale+ PCIe Integrate Block
//   This package contains some basic functions and definitions of the
//   PCIe Integrate Block.
//
//-FHDR--------------------------------------------------------------------

`include "hs_ifr_global.svh"
`include "hs_xus_pcie_parameters.svh"

`ifndef USE_DEFAULT_NETTYPE_WIRE
`default_nettype none
`else
`default_nettype wire
`endif

// Package for Xilinx UltraScale+ PCIe Integrate Block
package hs_xus_pcie_pkg;
    function automatic bit is_data_width_valid(int data_width);
        if ((data_width !=  64) && (data_width != 128) &&
                (data_width != 256) && (data_width != 512)) begin
            return 0;
        end

        return 1;
    endfunction : is_data_width_valid

    function automatic int get_cq_sideband_width(int cq_data_width);
        if (cq_data_width <= 256)      return `XUS_PCIE_CQ_TUSER_WIDTH_DWLEQ_256;
        else if (cq_data_width == 512) return `XUS_PCIE_CQ_TUSER_WIDTH_DWEQ_512;
        else $fatal(1, "Invalid CQ data width");
    endfunction : get_cq_sideband_width


    function automatic int get_cc_sideband_width(int cc_data_width);
        if (cc_data_width <= 256)      return `XUS_PCIE_CC_TUSER_WIDTH_DWLEQ_256;
        else if (cc_data_width == 512) return `XUS_PCIE_CC_TUSER_WIDTH_DWEQ_512;
        else $fatal(1, "Invalid CC data width");
    endfunction : get_cc_sideband_width

    // DWORD data

    localparam int PCIE_4DW_WIDTH    = 4 * `XUS_PCIE_DWORD_BIT_WIDTH;

    typedef logic [PCIE_4DW_WIDTH - 1:0] pcie_4dw_t;

    // These 2 types are for 64-bit CQ interface
    typedef logic [63:0]                                            pcie_4dw_lsb_t;
    typedef logic [$bits(pcie_4dw_t) - $bits(pcie_4dw_lsb_t) - 1:0] pcie_4dw_msb_t;

    localparam int PCIE_3DW_WIDTH    = 3 * `XUS_PCIE_DWORD_BIT_WIDTH;
    localparam int PCIE_3DW_BE_WIDTH = PCIE_3DW_WIDTH / 8;

    typedef logic [PCIE_3DW_WIDTH - 1:0]    pcie_3dw_t;
    typedef logic [PCIE_3DW_BE_WIDTH - 1:0] pcie_3dw_be_t;

    // Descriptors
    typedef enum logic [1:0]
    {
        ADDR_TYPE_UNTRANSLATED  = 2'b00,
        ADDR_TYPE_TRANSLATE_REQ = 2'b01,
        ADDR_TYPE_TRANSLATED    = 2'b10,
        ADDR_TYPE_REVERSED      = 2'b11
    } addr_type_e;

    typedef logic [`XUS_PCIE_DW_LEN_WIDTH - 1:0] dw_length_t;

    typedef enum logic [3:0]
    {
        // Memory request
        TRAN_TYPE_MEM_READ      = 4'b0000,
        TRAN_TYPE_MEM_WRITE     = 4'b0001,

        // IO request
        TRAN_TYPE_IO_READ       = 4'b0010,
        TRAN_TYPE_IO_WRITE      = 4'b0011,

        // Atomtic request
        TRAN_TYPE_ATOM_FETCHADD = 4'b0100,
        TRAN_TYPE_ATOM_UNC_SWAP = 4'b0101,
        TRAN_TYPE_ATOM_CMP_SWAP = 4'b0110,
        TRAN_TYPE_LOCKED_READ   = 4'b0111, // Only in legacy deviecs

        // Configuration
        TRAN_TYPE_TYP0_CONF_RD  = 4'b1000,
        TRAN_TYPE_TYP1_CONF_RD  = 4'b1001,
        TRAN_TYPE_TYP0_CONF_WR  = 4'b1010,
        TRAN_TYPE_TYP1_CONF_WR  = 4'b1011,

        // Messages
        TRAN_TYPE_MESSAGE       = 4'b1100,
        TRAN_TYPE_VENDOR_MSG    = 4'b1101,
        TRAN_TYPE_ATS_MESSAGE   = 4'b1110,

        // Reserved
        TRAN_TYPE_RESERVED      = 4'b1111
    } tran_type_e;


    typedef struct packed
    {
        logic [7:0] bus_id;
        logic [7:0] dev_func_id;
    } pcie_dev_id_s;


    typedef enum logic [2:0]
    {
        BAR_ID_0             = 3'b000,
        BAR_ID_1             = 3'b001,
        BAR_ID_2             = 3'b010,
        BAR_ID_3             = 3'b011,
        BAR_ID_4             = 3'b100,
        BAR_ID_5             = 3'b101,
        BAR_ID_EXPANSION_ROM = 3'b111
    } bar_id_e;


    typedef struct packed
    {
        logic id_based_ordering;
        logic relaxed_ordering;
        logic no_snoop;
    } desc_attr_s;


    typedef enum logic [2:0]
    {
        COMP_STATUS_SUCCESS     = 3'b000,
        COMP_STATUS_UNSUPPORTED = 3'b001,
        COMP_STATUS_ABORT       = 3'b100
    } comp_status_e;

    // Completer reQuest (CQ) descriptors
    // Descriptor for memory, IO, and atomtic operations
    typedef struct packed
    {
        logic         reserved_127;
        desc_attr_s   attr;
        logic [2:0]   transaction_class;
        logic [5:0]   bar_aperture;
        bar_id_e      bar_id;
        logic [7:0]   target_func;
        logic [7:0]   tag;
        pcie_dev_id_s requester_id;
        logic         reserved_79;
        tran_type_e   req_type;
        dw_length_t   dword_count;
        logic [61:0]  address_lsf2;
        addr_type_e   address_type;
    } cq_desc_mmio_atom_s;

    // Descriptor MSB for vendor defined, ATS and misc messages
    typedef struct packed
    {
        logic         reserved_127;
        desc_attr_s   attr;
        logic [2:0]   transaction_class;
        logic [5:0]   reserved_120;
        logic [2:0]   msg_routing;
        logic [7:0]   msg_code;
        logic [7:0]   tag;
        pcie_dev_id_s requester_id;
        logic         reserved_79;
        tran_type_e   req_type;
        logic [10:0]  dword_count;
    } cq_desc_msg_msb_s;

    // Descriptor for vendor defined messages
    typedef struct packed
    {
        cq_desc_msg_msb_s msg_msb;
        logic [31:0]    vendor_bytes;
        logic [15:0]    verdor_id;
        pcie_dev_id_s   destination_id;
    } cq_desc_vendor_s;

    // Descriptor for ATS messages
    typedef struct packed
    {
        cq_desc_msg_msb_s msg_msb;
        logic [63:0]      tl_header;
    } cq_desc_ats_msg_s;

    // Descriptor for other misc messages
    typedef struct packed
    {
        cq_desc_msg_msb_s msg_msb;
        logic [27:0]      reserved_63_36;
        logic [3:0]       obff_code;
        logic [15:0]      no_snoop_lat;
        logic [15:0]      snoop_lat;
    } cq_desc_misc_msg_s;

    // Descriptor for configuration messages
    typedef struct packed
    {
        logic         reserved_127;
        desc_attr_s   attr;
        logic [2:0]   transaction_class;
        logic         reserved_120;
        pcie_dev_id_s completer_id;
        logic [7:0]   tag;
        pcie_dev_id_s requester_id;
        logic         reserved_79;
        tran_type_e   req_type;
        logic [10:0]  dword_count;
        logic [75:0]  reserved_63_12;
        logic [3:0]   ext_reg_no;
        logic [5:0]   reg_number;
        logic [1:0]   reserved_1_0;
    } cq_desc_conf_s;

    function automatic tran_type_e get_cq_desc_req_type(pcie_4dw_t desc);
        automatic logic [3:0] bit_78_75;
        bit_78_75 = desc[78:75];
        return tran_type_e'(bit_78_75);
    endfunction : get_cq_desc_req_type

    // Completer Completion (CC) descriptors
    typedef struct packed
    {
        pcie_dev_id_s requester_id;
        logic         reserved_47;
        logic         poisoned_comp;
        comp_status_e comp_status;
        dw_length_t   dword_count;
        logic [1:0]   reserved_31_30;
        logic         locked_read_comp;
        logic [12:0]  byte_count;
        logic [5:0]   reserved_15_10;
        addr_type_e   addr_type;
        logic         reserved_7;
        logic [6:0]   lower_addr;
    } cc_desc_dw01_s;

    typedef struct packed
    {
        logic         force_ecrc;
        desc_attr_s   attr;
        logic [2:0]   transaction_class;
        logic         completer_id_en;
        pcie_dev_id_s completer_id;
        logic [7:0]   tag;
    } cc_desc_dw2_s;


    typedef struct packed
    {
        cc_desc_dw2_s  dw2;
        cc_desc_dw01_s dw01;
    } cc_desc_s;

    // Get how many payload need to pad after CC descriptor
    function automatic int get_num_dword_pad_cc_desc(int data_width);
        automatic int interface_dword;
        automatic int cc_desc_dword;
        interface_dword = data_width / `XUS_PCIE_DWORD_BIT_WIDTH;
        cc_desc_dword   = ($bits(cc_desc_s) / `XUS_PCIE_DWORD_BIT_WIDTH) % interface_dword;
        return interface_dword - cc_desc_dword;
    endfunction : get_num_dword_pad_cc_desc

    // Side-band signals from CQ interface
    // NOTE: Only for data width < 512-bit
    typedef struct packed
    {
        logic [2:0]  reserved;
        logic [31:0] parity;
        logic [7:0]  tph_st_tag;
        logic [1:0]  tph_type;
        logic        tph_present;
        logic        discontinue;
        logic        sop;
        logic [31:0] byte_en;
        logic [3:0]  last_be;
        logic [3:0]  first_be;
    } cq_sideband_s;

    // Side-band signal to CC interface
    typedef struct packed
    {
        logic [31:0] parity;
        logic        discontinue;
    } cc_sideband_s;

    typedef enum logic [1:0]
    {
        CQ_NP_REQ_NOCHANGE = 2'b00,
        CQ_NP_REQ_INCREASE = 2'b01
    } cq_np_req_e;

    typedef logic [5:0] cq_np_req_cnt_t;


    typedef struct packed
    {
        logic[3:0] last_be;
        logic[3:0] first_be;
    } be_advanced_s;

    // These functions will help to construct descriptor on CC interface
    function automatic logic[2:0] get_be_bytes(logic[3:0] be);
        return 3'(be[0]) + 3'(be[1]) + 3'(be[2]) + 3'(be[3]);
    endfunction : get_be_bytes
    
    function automatic logic[6:0] get_cc_low_addr(logic[3:0] first_be, logic[4:0] req_addr);
        automatic logic [1:0] low_addr_1_0;
        casez (first_be)
            4'b0000: low_addr_1_0 = 2'b00;
            4'b???1: low_addr_1_0 = 2'b00;
            4'b??10: low_addr_1_0 = 2'b01;
            4'b?100: low_addr_1_0 = 2'b10;
            4'b1000: low_addr_1_0 = 2'b11;
        endcase

        return {req_addr, low_addr_1_0};
    endfunction : get_cc_low_addr

    function automatic logic[12:0] get_byte_count(logic[3:0] first_be, logic [3:0] last_be, dw_length_t dw_count);
        if (dw_count == 0) begin 
            // No payload, force 1 full dword
            return 13'd4;
        end
        else if (dw_count == 1) begin
            // Only 1 dword, use first_be to determine
            return 13'(get_be_bytes(first_be));
        end
        else if (dw_count == 2) begin
            // Only 2 dword, use first_be and last_be to determine
            return 13'(get_be_bytes(first_be)) + 13'(get_be_bytes(last_be));
        end
        else begin
            return 13'(4 * (dw_count - 2)) + 13'(get_be_bytes(first_be)) + 13'(get_be_bytes(last_be));
        end
    endfunction : get_byte_count
endpackage : hs_xus_pcie_pkg