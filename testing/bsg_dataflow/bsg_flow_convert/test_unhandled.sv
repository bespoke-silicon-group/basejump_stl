// bsg_flow_convert cannot connect a sender whose valid depends on its flow
// control (ready_then_v, retry_then_v) to a receiver whose flow control
// depends on valid (v_then_yumi, v_then_retry). Passing the signals
// through would close the combinational loop v_i -> v_o -> fc_i -> fc_o
// -> v_i, so these pairs need a FIFO. For each of the four, the module
// must stop the simulation with "unhandled case requires fifo".
//
// UNHANDLED_PAIR picks the pair:
//   0: send_ready_then_v_p, recv_v_then_yumi_p
//   1: send_ready_then_v_p, recv_v_then_retry_p
//   2: send_retry_then_v_p, recv_v_then_yumi_p
//   3: send_retry_then_v_p, recv_v_then_retry_p

module test_unhandled();

  localparam pair_lp = `UNHANDLED_PAIR;

  wire [1:0] v_i = '0, fc_i = '0;
  wire [1:0] fc_o, v_o;

  bsg_flow_convert #(.send_ready_then_v_p  (pair_lp == 0 || pair_lp == 1 ? 1 : 0)
                     ,.send_retry_then_v_p (pair_lp == 2 || pair_lp == 3 ? 1 : 0)
                     ,.recv_v_then_yumi_p  (pair_lp == 0 || pair_lp == 2 ? 1 : 0)
                     ,.recv_v_then_retry_p (pair_lp == 1 || pair_lp == 3 ? 1 : 0)
                     ,.width_p(2)
                     ) dut
    (.v_i(v_i)
     ,.fc_o(fc_o)
     ,.v_o(v_o)
     ,.fc_i(fc_i)
     );

  // The module's own check stops the simulation at time 0.
  initial begin
    #1;
    $fatal(1, "[BSG_ERROR] bsg_flow_convert accepted unhandled pair %0d, which needs a FIFO", pair_lp);
  end

endmodule
