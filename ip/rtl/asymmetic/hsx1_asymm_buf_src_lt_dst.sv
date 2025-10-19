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
// FILE NAME: hsx1_asymm_buf_src_lt_dst.sv
// AUTHOR:    Onodera Tsusaki
// EMAIL:     apertureelectronic@outlook.com
//-------------------------------------------------------------------------
// RELEASE VERSION: 0.1a0
// VERSION DESCRIPTION: First Edition
//-------------------------------------------------------------------------
// RELEASES:
// VERSION    AUTHOR        RELEASE DATE  DESCRIPTION
// 0.1a0      O. Tsusaki    2025/10/4     First Edition
//-------------------------------------------------------------------------
// PURPOSE: Asymmetic buffer with handshake for source DW < destination DW
//
//-------------------------------------------------------------------------
// PARAMETERS:
// PARAMETER NAME      RANGE            DESCRIPTION       DEFAULT VALUE
// SRC_DATA_WIDTH      0-DST_DATA_WIDTH Src. data width   64
// DST_DATA_WIDTH      0-1024           Dest. data width  256
//-FHDR--------------------------------------------------------------------

`include "hs_ifr_global.svh"

`ifndef USE_DEFAULT_NETTYPE_WIRE
`default_nettype none
`else
`default_nettype wire
`endif

// Asymmetic buffer with handshake for source DW < destination DW
module hsx1_asymm_buf_src_lt_dst
#(
    parameter int SRC_DATA_WIDTH = 64,
    parameter int DST_DATA_WIDTH = 256,
    `LP_MODULE int SRC_STRB_WIDTH = SRC_DATA_WIDTH / 8,
    `LP_MODULE int DST_STRB_WIDTH = DST_DATA_WIDTH / 8,
    `LP_MODULE int DW_MULTIPLIER  = DST_DATA_WIDTH / SRC_DATA_WIDTH
)
(
    // Clock & reset
    input  logic                        clk,
    input  logic                        aresetn,

    // Source data path
    input  logic [SRC_DATA_WIDTH - 1:0] src_data,
    input  logic [SRC_STRB_WIDTH - 1:0] src_strb,
    input  logic                        src_valid,
    //  Last signal, force send to destination whatever the buffer is full
    input  logic                        src_last,
    output logic                        src_ready,

    // Destination data path
    output logic [DST_DATA_WIDTH - 1:0] dst_data,
    output logic [DST_STRB_WIDTH - 1:0] dst_strb,
    output logic [DW_MULTIPLIER - 1:0]  dst_valid,
    output logic                        dst_last,
    input  logic                        dst_ready
);

localparam    int NUM_BUFFER_SEGS                      = DW_MULTIPLIER - 1;

typedef logic [SRC_DATA_WIDTH - 1:0]  src_data_t;
typedef logic [SRC_STRB_WIDTH - 1:0]  src_strb_t;
typedef logic [DST_DATA_WIDTH - 1:0]  dst_data_t;
typedef logic [DST_STRB_WIDTH - 1:0]  dst_strb_t;
typedef logic [DW_MULTIPLIER - 1:0]   dst_valid_t;
typedef logic [NUM_BUFFER_SEGS - 1:0] dst_buf_seg_t;

// Generate variable
genvar            idx;

// Assertions
`GENERATE_START
if (SRC_DATA_WIDTH >= DST_DATA_WIDTH) begin
    initial $fatal(1, "This module only support source DW (%d) < destination DW (%d).", SRC_DATA_WIDTH, DST_DATA_WIDTH);
end

if (DST_DATA_WIDTH % SRC_DATA_WIDTH != 0) begin
    initial $fatal(1, "This module only support integer multiplier of data width.");
end
`GENERATE_END

// Alias for source data (to avoid pass-through warning)
src_data_t        src_data_alias;
src_strb_t        src_strb_alias;

// Internal readback signals
logic             src_ready_int;
dst_valid_t       dst_valid_int;
logic             dst_valid_any;

// Combine signals
logic             src_handshake;
logic             dst_handshake;

// Buffers to store the data has not been sent
src_data_t        dst_buffer       [NUM_BUFFER_SEGS];
src_strb_t        dst_strb_buffer  [NUM_BUFFER_SEGS];

// Enable signal for each segment
dst_buf_seg_t     dst_buffer_sel;
dst_buf_seg_t     dst_buffer_we;

// Data valid flag for mask
logic             dst_buffer_clr;
dst_buf_seg_t     dst_buffer_valid;

// FSM flag
logic             transfer_state;

// Assignment of alias
assign src_data_alias        = src_data;
assign src_strb_alias        = src_strb;

// Assignment of combine signals
assign src_handshake         = src_ready_int && src_valid;
assign dst_handshake         = dst_valid_any && dst_ready;
assign dst_valid_any         = |dst_valid_int;

// Start, BUFFER state, if a new data coming from the source path (src_valid = 1)
// we can receive it immediately and write to the buffer which selected by
// the segment selector (dst_buffer_sel)
// When handshake occurred, left shift the segment selector to next buffer

// There is a special saturation, if a last signal comes before all segment
// buffered, we can allow the source data pass to destination
// Unbuffered segments will has a 'invalid' flag, which results the output
// valid signal be 0

// src_ready = 1,         dst_valid[N:0] = 0 (last = 0)
// src_ready = dst_ready, dst_valid[Q] = src_valid
//                        dst_valid[N:Q+1] = 0,
//                        dst_valid[Q-1:0] = 1
//                                                  (last = 1, Q = current segment)

// When the MSB of segment selector is 1, and a source handshake occurred,
// we need to enter TRANSFER state.
// TRANSFER state, we must pass the destiantion handshake state to source,
// that is
// src_ready = dst_ready, dst_valid[N:0] = src_valid
// and if the destination handshake occurred, we can return to BUFFER state
// Also in TRANSFER mode, we do not allow any write to the buffer

// FSM
always_ff @(posedge clk, negedge aresetn) begin : fsm
    if (!aresetn) begin
        transfer_state   <= '0;                       // Reset to BUFFER state
        dst_buffer_sel   <= $bits(dst_buf_seg_t)'(1); // Select first buffer
    end
    else begin
        if (!transfer_state) begin
            if (src_handshake) begin
                if (src_last) begin
                    // If a last coming before all segment buffered,
                    // means there is no more data will come.
                    // We can reset all registers now
                    dst_buffer_sel <= $bits(dst_buf_seg_t)'(1); // Re-seelct first buffer
                end
                else if (dst_buffer_sel[$bits(dst_buf_seg_t) - 1]) begin
                    // If last buffer has been selected and source handshake occurred
                    transfer_state <= '1;                       // Enter the transfer state
                    dst_buffer_sel <= '0;                       // Disable write of all segment of buffer
                end
                else begin
                    // Left shift the selector to select next segment of buffer
                    dst_buffer_sel <= {dst_buffer_sel[$bits(dst_buf_seg_t) - 2:0], 1'b0};
                end
            end
        end
        else begin
            if (dst_handshake) begin
                transfer_state <= '0;                       // Exit the transfer state
                dst_buffer_sel <= $bits(dst_buf_seg_t)'(1); // Re-select first buffer
            end
        end
    end
end : fsm

// Buffer valid register
//  Clear all buffer valid when
assign dst_buffer_clr        = (transfer_state && dst_handshake) ||            // 1. All segment has been sent
    (!transfer_state && src_handshake && src_last);                            // 2. A last coming during BUFFER state

`GENERATE_START
for (idx = 0; idx < DW_MULTIPLIER - 1; idx++) begin : gen_buf_valid
    hs_unit_dff_ce_sclr #(
        .RESET_VALUE(1'b0 ),
        .DATA_TYPE  (logic)
    )
    dst_buffer_valid_dff_inst
    (
        .clk    (clk                  ),
        .aresetn(aresetn              ),
        .sclr   (dst_buffer_clr       ),
        .ce     (dst_buffer_we[idx]   ), // When a data stored into the buffer,
        .din    (1'b1                 ), // we can make it valid
        .dout   (dst_buffer_valid[idx])
    );
end : gen_buf_valid
`GENERATE_END

// Ready & valid in different state
always_comb begin : src_rdy_state
    if (transfer_state) begin
        src_ready_int = dst_ready;
    end
    else begin
        src_ready_int = src_last ? dst_ready : '1;
    end
end : src_rdy_state

`GENERATE_START
for (idx = 0; idx < DW_MULTIPLIER; idx++) begin : gen_dst_vld
    always_comb begin : dst_vld_state
        if (transfer_state) begin
            dst_valid_int[idx] = src_valid;
        end
        else if (src_last) begin
            if (idx < NUM_BUFFER_SEGS) begin
                // Valid of each bit:
                //  1. Buffered segments are valid
                //  2. Current segment to be buffered is valid, it can be transfered directly
                //  3. Other segments are invalid
                // NOTE: Only the source data valid then we can output destination valid.
                dst_valid_int[idx] = src_valid && (dst_buffer_sel[idx] || dst_buffer_valid[idx]);
            end
            else begin
                // When we see last in BUFFER state, it means the output data
                // must not be complete, so last bit of valid must be 0
                dst_valid_int[idx] = '0;
            end
        end
        else begin
            dst_valid_int[idx] = '0;
        end
    end : dst_vld_state
end : gen_dst_vld
`GENERATE_END

// Destination buffer
`GENERATE_START
for (idx = 0; idx < NUM_BUFFER_SEGS; idx++) begin : gen_dst_buf
    assign dst_buffer_we[idx] = dst_buffer_sel[idx] && src_handshake;

    hs_unit_dff_noreset_ce #(
        .DATA_TYPE(src_data_t)
    )
    dst_buffer_dff_inst
    (
        .clk (clk               ),
        .ce  (dst_buffer_we[idx]), // When source handshake
        .din (src_data_alias    ), // we can store the data to buffer
        .dout(dst_buffer[idx]   )
    );

    hs_unit_dff_noreset_ce #(
        .DATA_TYPE(src_strb_t)
    )
    dst_strb_buffer_dff_inst
    (
        .clk (clk                 ),
        .ce  (dst_buffer_we[idx]  ),
        .din (src_strb_alias      ),
        .dout(dst_strb_buffer[idx])
    );
end : gen_dst_buf
`GENERATE_END

// Segment combine for output
`GENERATE_START
for (idx = 0; idx < DW_MULTIPLIER; idx++) begin : comb_output
    if (idx == NUM_BUFFER_SEGS) begin : last_seg
        // The last segment of data is directly from the source
        assign dst_data[idx * SRC_DATA_WIDTH +: SRC_DATA_WIDTH] = dst_valid_int[idx] ? src_data_alias : '0;
        assign dst_strb[idx * SRC_STRB_WIDTH +: SRC_STRB_WIDTH] = dst_valid_int[idx] ? src_strb_alias : '0;
    end : last_seg
    else begin : other_seg
        // Other segment data can from following source:
        //  1. Segment buffer (if buffer is valid)
        //  2. Direct from source (when the last signal asserted but buffer is not valid)
        assign dst_data[idx * SRC_DATA_WIDTH +: SRC_DATA_WIDTH] = dst_buffer_valid[idx] ?
            dst_buffer[idx] :
            src_data_alias;
        assign dst_strb[idx * SRC_STRB_WIDTH +: SRC_STRB_WIDTH] = dst_buffer_valid[idx] ?
            dst_strb_buffer[idx] :
            src_strb_alias;
    end : other_seg
end : comb_output
`GENERATE_END

// Output
assign src_ready             = src_ready_int;
assign dst_valid             = dst_valid_int;

// LAST signal
// When we meet the LAST signal from source, the module will send data immediately
// So we can directly pass the source LAST signal to destiantion
always_comb begin : last_pass
    dst_last = src_last;
end : last_pass


endmodule : hsx1_asymm_buf_src_lt_dst