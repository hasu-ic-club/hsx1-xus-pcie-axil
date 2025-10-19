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
// FILE NAME: hsx1_asymm_buf_src_gt_dst.sv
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
// PURPOSE: Asymmetic buffer with handshake for source DW > destination DW
//
//-------------------------------------------------------------------------
// PARAMETERS:
// PARAMETER NAME      RANGE            DESCRIPTION       DEFAULT VALUE
// SRC_DATA_WIDTH      0-1024           Src. data width   128
// DST_DATA_WIDTH      0-SRC_DATA_WIDTH Dest. data width  32
//-FHDR--------------------------------------------------------------------

`include "hs_ifr_global.svh"

`ifndef USE_DEFAULT_NETTYPE_WIRE
`default_nettype none
`else
`default_nettype wire
`endif

// Asymmetic buffer with handshake for source DW > destination DW
module hsx1_asymm_buf_src_gt_dst
#(
    parameter int SRC_DATA_WIDTH = 128,
    parameter int DST_DATA_WIDTH = 32,
    `LP_MODULE int SRC_STRB_WIDTH = SRC_DATA_WIDTH / 8,
    `LP_MODULE int DST_STRB_WIDTH = DST_DATA_WIDTH / 8
)
(
    // Clock & reset
    input  logic                        clk,
    input  logic                        aresetn,

    // Source data path
    input  logic [SRC_DATA_WIDTH - 1:0] src_data,
    input  logic [SRC_STRB_WIDTH - 1:0] src_strb,
    input  logic                        src_valid,
    input  logic                        src_last,
    output logic                        src_ready,

    // Destination data path
    output logic [DST_DATA_WIDTH - 1:0] dst_data,
    output logic [DST_STRB_WIDTH - 1:0] dst_strb,
    output logic                        dst_valid,
    output logic                        dst_last,
    input  logic                        dst_ready
);

localparam        DW_MULTIPLIER                           = SRC_DATA_WIDTH / DST_DATA_WIDTH;
localparam        NUM_BUFFER_SEGS                         = DW_MULTIPLIER - 1;
localparam        BUFFER_WIDTH                            = DST_DATA_WIDTH * NUM_BUFFER_SEGS;
localparam        STRB_BUFFER_WIDTH                       = DST_STRB_WIDTH * NUM_BUFFER_SEGS;
localparam        SEG_CNT_WIDTH                           = $clog2(DW_MULTIPLIER);

typedef logic [SRC_DATA_WIDTH - 1:0]    src_data_t;
typedef logic [SRC_STRB_WIDTH - 1:0]    src_strb_t;
typedef logic [BUFFER_WIDTH - 1:0]      src_buffer_t;
typedef logic [STRB_BUFFER_WIDTH - 1:0] src_strb_buffer_t;
typedef logic [DST_DATA_WIDTH - 1:0]    dst_data_t;
typedef logic [DST_STRB_WIDTH - 1:0]    dst_strb_t;
typedef logic [SEG_CNT_WIDTH - 1:0]     seg_cnt_t;
typedef logic [NUM_BUFFER_SEGS - 1:0]   seg_valid_t;

// Generate variable
genvar            idx;

// Assertions
`GENERATE_START
if (SRC_DATA_WIDTH <= DST_DATA_WIDTH) begin
    initial $fatal(1, "This module only support source DW (%d) > destination DW (%d).", SRC_DATA_WIDTH, DST_DATA_WIDTH);
end

if (SRC_DATA_WIDTH % DST_DATA_WIDTH != 0) begin
    initial $fatal(1, "This module only support integer multiplier of data width.");
end
`GENERATE_END

// Internal readback signals
logic             src_ready_int;
logic             dst_valid_int;

// Combine signals
logic             src_handshake;
logic             dst_handshake;

// The source data has been splited into 2 segments
// One is the LSB, which un-buffered and pass directly
// to output. The other one is to the buffer.
src_buffer_t      src_data_msb;
src_strb_buffer_t src_strb_msb;
dst_data_t        src_data_lsb;
dst_strb_t        src_strb_lsb;

// A buffer to store the data has not been sent
src_buffer_t      src_buffer;
src_strb_buffer_t src_strb_buffer;
dst_data_t        src_buffer_seg      [NUM_BUFFER_SEGS];
dst_strb_t        src_strb_buffer_seg [NUM_BUFFER_SEGS];

// A register to indicate which segment is valid
dst_strb_t        src_strb_tobuf_seg  [NUM_BUFFER_SEGS];
logic             src_only1_valid_seg;
seg_valid_t       src_seg_valid;
seg_valid_t       src_seg_valid_reg;

// LAST signal register
logic             src_last_reg;

// Segment counter
// To count how many segment of source data has been sent
logic             seg_cnt_clr;
logic             seg_cnt_we;
seg_cnt_t         seg_cnt;
seg_cnt_t         seg_cnt_next;
logic             last_seg;
logic             all_data_sent;

// FSM flag
logic             transfer_state;

// Assignment of combine signals
assign src_handshake       = src_ready_int && src_valid;
assign dst_handshake       = dst_valid_int && dst_ready;

// Start, IDLE state, if a new data coming from the source path (src_valid = 1),
// we can check the destination status:
// dst_ready = 1  -> a immediate handshake occurred, pass LSB data, buffer MSB data
//                   Then, go to TRANSFER state
// dst_ready = 0  -> wait the dst_ready goes to 1
// So in IDLE state, src_ready = dst_ready, dst_valid = src_valid

// TRANSFER state, we must pull down the src_ready until we sent all data.
// And the dst_valid will hold 1 until all data has been sent.
// We monitor the dst_handshake signal that if a successful handshake occurred,
// we can increase the segment counter for next

// When the segment counter = SEGMENT - 1, and destination handshake occurred,
// we can confirm all data has been sent, then we return to IDLE state

// FSM
always_ff @(posedge clk, negedge aresetn) begin : fsm
    if (!aresetn) begin
        transfer_state <= '0; // Reset to IDLE state
    end
    else begin
        if (!transfer_state) begin : in_idle_state
            if (src_handshake && !src_only1_valid_seg) begin
                // Enter transfer state if we have more than 1 valid segment
                transfer_state <= '1;
            end
        end : in_idle_state
        else begin : in_transfer_state
            if (all_data_sent) begin
                transfer_state <= '0; // Exit the transfer state
            end
        end : in_transfer_state
    end
end : fsm

// Segment counter
assign seg_cnt_we          = transfer_state ? dst_handshake : src_handshake;
assign seg_cnt_clr         = transfer_state ? all_data_sent : src_only1_valid_seg;
assign seg_cnt_next        = seg_cnt + 'd1;

hs_unit_dff_ce_sclr #(
    .RESET_VALUE(seg_cnt_t'(0)),
    .DATA_TYPE  (seg_cnt_t    )
)
seg_cnt_dff_inst
(
    .clk    (clk         ),
    .aresetn(aresetn     ),
    .sclr   (seg_cnt_clr ),
    .ce     (seg_cnt_we  ),
    .din    (seg_cnt_next),
    .dout   (seg_cnt     )
);

// Ready & valid in different state
assign src_ready_int       = transfer_state ? '0 : dst_ready;
assign dst_valid_int       = transfer_state ? '1 : src_valid;

// Last segment
always_comb begin : last_seg_dete
    if (seg_cnt == DW_MULTIPLIER - 1) begin
        // This is the real last segment
        last_seg = '1;
    end
    else begin
        // For other segments, if next segment is invalid,
        // then this is the last segment
        // NOTE: The src_seg_valid_reg only indicates the MSB segments,
        //       so index 0 corresponds to segment 1.
        //       We need to check segment[seg_cnt + 1]'s validation,
        //       so we pass seg_cnt directly to the register (seg_cnt + 1 - 1)
        last_seg = !src_seg_valid_reg[seg_cnt];
    end
end : last_seg_dete

// All data sent
assign all_data_sent       = last_seg && dst_handshake;

// Split source data to segments
assign src_data_lsb        = src_data[0 +: DST_DATA_WIDTH];
assign src_data_msb        = src_data[DST_DATA_WIDTH +: $bits(src_buffer_t)];
assign src_strb_lsb        = src_strb[0 +: DST_STRB_WIDTH];
assign src_strb_msb        = src_strb[DST_STRB_WIDTH +: $bits(src_strb_buffer_t)];

// Source buffer
hs_unit_dff_noreset_ce #(
    .DATA_TYPE(src_buffer_t)
)
src_buffer_dff_inst
(
    .clk (clk                                  ),
    .ce  (src_handshake && !src_only1_valid_seg), // When source handshake and >1 valid segment,
    .din (src_data_msb                         ), // we can store the data to buffer
    .dout(src_buffer                           )
);


hs_unit_dff_noreset_ce #(
    .DATA_TYPE(src_strb_buffer_t)
)
src_strb_buffer_dff_inst
(
    .clk (clk                                  ),
    .ce  (src_handshake && !src_only1_valid_seg),
    .din (src_strb_msb                         ),
    .dout(src_strb_buffer                      )
);

// Segment valid flag
// We can extract the valid flag from strb.
// Each bit of strb indicates a byte is valid or not,
// and we have DW_MULTIPLIER segments, i.e. we can split the strb
// into DW_MULTIPLIER groups, for each group, if any bit is valid,
// then the segment is valid.
// The LSB segment is not buffered, so we only need to care about that.
// Use src_strb_tobuf_seg to generate the valid flag
`GENERATE_START
for (idx = 0; idx < NUM_BUFFER_SEGS; idx++) begin : gen_seg_valid
    assign src_seg_valid[idx] = |src_strb_tobuf_seg[idx];
end : gen_seg_valid
`GENERATE_END

// If no MSB segment is valid, then we only have 1 valid segment
assign src_only1_valid_seg = !(|src_seg_valid);

hs_unit_dff_noreset_ce #(
    .DATA_TYPE(seg_valid_t)
)
src_seg_valid_dff_inst
(
    .clk (clk                                  ),
    .ce  (src_handshake && !src_only1_valid_seg),
    .din (src_seg_valid                        ),
    .dout(src_seg_valid_reg                    )
);

// LAST signal register
hs_unit_dff_noreset_ce #(
    .DATA_TYPE(logic)
)
last_dff_inst
(
    .clk (clk                                  ),
    .ce  (src_handshake && !src_only1_valid_seg),
    .din (src_last                             ),
    .dout(src_last_reg                         )
);

// Pass LAST signal
always_comb begin : last_signal_gen
    if (!transfer_state) begin
        if (src_handshake && src_only1_valid_seg) begin
            // In non-transfer state, if a single segment data
            // coming, then pass the last signal to destination
            dst_last = src_last;
        end
        else begin
            // Or, we must set last signal 1 or 0 in last segment
            // We buffered the LAST signal from source into last sig. register
            dst_last = '0;
        end
    end
    else begin
        // Pass the buffered last signal when we send the last segment
        dst_last = last_seg ? src_last_reg : '0;
    end
end : last_signal_gen

// Multiplexier for output
always_comb begin : mux_dout
    if (!(|seg_cnt)) begin
        // When segment counter is 0, LSB of source data
        // will passed to destination directly
        dst_data = src_data_lsb;
        dst_strb = src_strb_lsb;
    end
    else begin
        // Else, we will select the segment in the buffer
        dst_data = src_buffer_seg[seg_cnt - 1];
        dst_strb = src_strb_buffer_seg[seg_cnt - 1];
    end
end : mux_dout

// Segment split for strb to buffer (from input)
`GENERATE_START
for (idx = 0; idx < NUM_BUFFER_SEGS; idx++) begin : seg_strb_tobuf
    assign src_strb_tobuf_seg[idx] = src_strb_msb[idx * DST_STRB_WIDTH +: DST_STRB_WIDTH];
end : seg_strb_tobuf
`GENERATE_END

// Segment split for source buffer
`GENERATE_START
for (idx = 0; idx < NUM_BUFFER_SEGS; idx++) begin : seg_src_buffer
    assign src_buffer_seg[idx]      = src_buffer[idx * DST_DATA_WIDTH +: DST_DATA_WIDTH];
    assign src_strb_buffer_seg[idx] = src_strb_buffer[idx * DST_STRB_WIDTH +: DST_STRB_WIDTH];
end : seg_src_buffer
`GENERATE_END

// Output
assign src_ready           = src_ready_int;
assign dst_valid           = dst_valid_int;

endmodule : hsx1_asymm_buf_src_gt_dst