// Exhaustive test of bsg_flow_convert for every send_/recv_ pair that it
// accepts, with width_p=2.
//
// The four pairs that need a FIFO are left out, because the module stops
// the simulation for them; test_unhandled.sv checks those. The pairs used
// by bsg_murn_converter are (send_v_and_ready_p, recv_v_and_retry_p) and
// (send_retry_then_v_p, recv_v_and_ready_p).
//
// Each pair connects the module to a model of the sender and a model of
// the receiver. Per lane, the models have three free inputs:
//
//   want   : the sender has an item
//   accept : the receiver would take an item
//   dc     : what a v_then_retry receiver drives on retry while v is low,
//            where retry means nothing
//
// For every combination of the three, the test checks in each lane that
//
//   1. a v_then_yumi sender never gets yumi without valid,
//   2. a ready_then_v receiver never gets valid without ready,
//   3. the sender and the receiver see the same transfers, and
//   4. an item moves exactly when the sender has one and the receiver
//      would take it.

module check_pair
  // send_p: 0 v_and_ready, 1 v_then_yumi, 2 ready_then_v, 3 retry_then_v,
  //         4 v_and_retry
  // recv_p: 0 v_and_ready, 1 v_then_yumi, 2 ready_then_v, 3 v_and_retry,
  //         4 v_then_retry
  #(parameter send_p = 0
    , parameter recv_p = 0
    , parameter width_p = 2
    )
   (output logic done_o
    , output logic [31:0] errors_o
    );

  localparam send_yumi_lp  = (send_p == 1);
  localparam send_ready_lp = (send_p == 0) || (send_p == 2);
  localparam recv_yumi_lp  = (recv_p == 1);
  localparam recv_ready_lp = (recv_p == 0) || (recv_p == 2);

  logic [width_p-1:0] want, accept, dc;
  wire  [width_p-1:0] v_i, fc_o, v_o, fc_i;

  bsg_flow_convert #(.send_v_and_ready_p   (send_p == 0 ? 1 : 0)
                     ,.send_v_then_yumi_p  (send_p == 1 ? 1 : 0)
                     ,.send_ready_then_v_p (send_p == 2 ? 1 : 0)
                     ,.send_retry_then_v_p (send_p == 3 ? 1 : 0)
                     ,.send_v_and_retry_p  (send_p == 4 ? 1 : 0)
                     ,.recv_v_and_ready_p  (recv_p == 0 ? 1 : 0)
                     ,.recv_v_then_yumi_p  (recv_p == 1 ? 1 : 0)
                     ,.recv_ready_then_v_p (recv_p == 2 ? 1 : 0)
                     ,.recv_v_and_retry_p  (recv_p == 3 ? 1 : 0)
                     ,.recv_v_then_retry_p (recv_p == 4 ? 1 : 0)
                     ,.width_p(width_p)
                     ) dut
    (.v_i(v_i)
     ,.fc_o(fc_o)
     ,.v_o(v_o)
     ,.fc_i(fc_i)
     );

  // The sender drives v_i. Its fc_o is yumi, ready or retry.
  if (send_p == 2)       // ready_then_v: valid only while ready
    assign v_i = want & fc_o;
  else if (send_p == 3)  // retry_then_v: valid only while not retrying
    assign v_i = want & ~fc_o;
  else
    assign v_i = want;

  // The receiver drives fc_i: yumi, ready or retry.
  if (recv_p == 1)       // v_then_yumi: yumi only with valid
    assign fc_i = v_o & accept;
  else if (recv_p == 3)  // v_and_retry
    assign fc_i = ~accept;
  else if (recv_p == 4)  // v_then_retry: retry is free while v is low
    assign fc_i = (v_o & ~accept) | (~v_o & dc);
  else                   // v_and_ready, ready_then_v
    assign fc_i = accept;

  // A transfer is yumi, valid with ready, or valid without retry.
  wire [width_p-1:0] sent = send_yumi_lp  ? fc_o
                          : send_ready_lp ? (v_i & fc_o)
                          :                 (v_i & ~fc_o);
  wire [width_p-1:0] received = recv_yumi_lp  ? fc_i
                              : recv_ready_lp ? (v_o & fc_i)
                              :                 (v_o & ~fc_i);

  function automatic string send_name();
    case (send_p)
      0: return "send_v_and_ready_p";
      1: return "send_v_then_yumi_p";
      2: return "send_ready_then_v_p";
      3: return "send_retry_then_v_p";
      default: return "send_v_and_retry_p";
    endcase
  endfunction

  function automatic string recv_name();
    case (recv_p)
      0: return "recv_v_and_ready_p";
      1: return "recv_v_then_yumi_p";
      2: return "recv_ready_then_v_p";
      3: return "recv_v_and_retry_p";
      default: return "recv_v_then_retry_p";
    endcase
  endfunction

  int checks = 0, shown = 0;
  bit lane_failed;

  task automatic fail(input string what, input int lane);
    lane_failed = 1'b1;
    shown++;
    if (shown <= 4)
      $display("[BSG_ERROR] %s, %s, lane %0d: %s (want=%b accept=%b dc=%b: v_i=%b fc_o=%b v_o=%b fc_i=%b)"
               , send_name(), recv_name(), lane, what
               , want, accept, dc, v_i, fc_o, v_o, fc_i);
  endtask

  initial begin
    done_o = 1'b0;
    errors_o = 0;
    for (int k = 0; k < (1 << (3*width_p)); k++) begin
      {dc, accept, want} = k[3*width_p-1:0];
      #1;
      for (int j = 0; j < width_p; j++) begin
        checks++;
        lane_failed = 1'b0;
        if (send_yumi_lp && fc_o[j] !== 1'b0 && v_i[j] !== 1'b1)
          fail("yumi without valid", j);
        if (recv_p == 2 && v_o[j] !== 1'b0 && fc_i[j] !== 1'b1)
          fail("valid without ready", j);
        if (sent[j] !== received[j])
          fail("the sender and the receiver see different transfers", j);
        if (sent[j] !== (want[j] & accept[j]))
          fail("a transfer does not match want & accept", j);
        if (lane_failed)
          errors_o++;
      end
    end
    $display("%s, %s: %0d of %0d lane checks failed"
             , send_name(), recv_name(), errors_o, checks);
    done_o = 1'b1;
  end

endmodule

module test();

  localparam pairs_lp = 25;

  wire [pairs_lp-1:0] done;
  wire [31:0]         errors [pairs_lp-1:0];

  for (genvar s = 0; s < 5; s++) begin : send
    for (genvar r = 0; r < 5; r++) begin : recv
      // A sender whose valid depends on its flow control (ready_then_v,
      // retry_then_v) and a receiver whose flow control depends on valid
      // (v_then_yumi, v_then_retry) need a FIFO between them.
      if ((s == 2 || s == 3) && (r == 1 || r == 4)) begin : fifo
        assign done[5*s+r] = 1'b1;
        assign errors[5*s+r] = 0;
      end
      else begin : pair
        check_pair #(.send_p(s), .recv_p(r)) check
          (.done_o(done[5*s+r])
           ,.errors_o(errors[5*s+r])
           );
      end
    end
  end

  initial begin
    int failed;
    wait (&done === 1'b1);
    failed = 0;
    for (int k = 0; k < pairs_lp; k++)
      if (errors[k] != 0)
        failed++;
    if (failed != 0)
      $fatal(1, "[BSG_ERROR] bsg_flow_convert: %0d of 21 send/recv pairs failed", failed);
    $display("[BSG_FINISH] bsg_flow_convert: all 21 send/recv pairs passed");
    $finish;
  end

endmodule
