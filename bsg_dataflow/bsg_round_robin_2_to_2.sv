// this is intended for round robining
// on the input to a pair of fifos.
//
// the model is that you have a one or two parallel elements
// that you want to enqueue into a pair of FIFOs.
// because at times you will only enque one element, the next
// fifo to enque may be the second fifo. This module swizzles
// the inputs to the two fifos accordingly.
//
// the second element is enqueued only together with the first
// one: ready_o[1] is high only if both fifos are ready. otherwise
// the second element could overtake the first one.

`include "bsg_defines.sv"

module bsg_round_robin_2_to_2 #(parameter `BSG_INV_PARAM(width_p )
				)
   (input clk_i
    , input reset_i
    , input [width_p*2-1:0] data_i
    , input [1:0] v_i
    , output [1:0] ready_o

    , output [width_p*2-1:0] data_o
    , output [1:0] v_o
    , input [1:0] ready_i
    );

   logic head_r;

   always_ff @(posedge clk_i)
     if (reset_i)
       head_r <= 0;
     else
       // or ^ {head_r, v_o & ready_i};
       head_r <= ^ {head_r, v_i & ready_o};

   // ready_i of the fifo that each element goes to
   wire [1:0] el_ready = head_r ? { ready_i[0], ready_i[1] } : ready_i;

   // the second element goes only together with the first one. its
   // valid is gated too, so that its fifo does not take it while
   // ready_o[1] is low.
   wire [1:0] el_v = { v_i[1] & el_ready[0], v_i[0] };

   assign data_o  = head_r ? { data_i[0+:width_p], data_i[width_p+:width_p] } : data_i;
   assign v_o = head_r ? { el_v[0], el_v[1] } : el_v;
   assign ready_o = { el_ready[1] & el_ready[0], el_ready[0] };

endmodule // bsg_round_robin_2_to_2

`BSG_ABSTRACT_MODULE(bsg_round_robin_2_to_2)

