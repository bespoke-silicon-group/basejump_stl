// Check how many credits bsg_async_credit_counter gives after reset, and
// after tokens are returned, including counters wider than 32 bits.
//
// Each checker drives its own w_ and r_ clocks, one edge at a time, and
// resets the counter as its header describes (the synchronous procedure,
// or the ASYNC RESET PROCEDURE with use_async_w_reset_p=1). The spender
// then decrements whenever r_credits_avail_o is high until it goes low,
// with no tokens returned: it must get exactly max_tokens_p << decimation
// credits if start_full_p=1, and none if start_full_p=0. Then, in each
// round, a few tokens come back, and after the synchronizers have settled
// the spender must get exactly that many tokens' worth of credits.
//
// The extra_margin_p=31 and 32 checkers make the token counter 32 and 33
// bits wide; the reset value must be right at those widths too.

`include "bsg_defines.sv"

module bsg_async_credit_counter_reset_check
  #(parameter `BSG_INV_PARAM(max_tokens_p)
    , parameter `BSG_INV_PARAM(lg_credit_to_token_decimation_p)
    , parameter extra_margin_p      = 0
    , parameter start_full_p        = 1
    , parameter use_async_w_reset_p = 0
    , parameter count_negedge_p     = 0
    , parameter rounds_p            = 12
    )
   (output logic done_o);

   localparam longint credits_per_token_lp = longint'(1) << lg_credit_to_token_decimation_p;
   localparam longint initial_credits_lp   = start_full_p ? max_tokens_p * credits_per_token_lp : 0;

   logic w_clk, w_reset, w_inc, r_clk, r_reset, r_dec;
   wire  r_avail;

   bsg_async_credit_counter #(.max_tokens_p(max_tokens_p)
                              ,.lg_credit_to_token_decimation_p(lg_credit_to_token_decimation_p)
                              ,.count_negedge_p(count_negedge_p)
                              ,.extra_margin_p(extra_margin_p)
                              ,.start_full_p(start_full_p)
                              ,.use_async_w_reset_p(use_async_w_reset_p)
                              ) dut
     (.w_clk_i             (w_clk)
      ,.w_inc_token_i      (w_inc)
      ,.w_reset_i          (w_reset)
      ,.r_clk_i            (r_clk)
      ,.r_reset_i          (r_reset)
      ,.r_dec_credit_i     (r_dec)
      ,.r_infinite_credits_i(1'b0)
      ,.r_credits_avail_o  (r_avail)
      );

   string name;

   // One full w_ clock cycle; tokens are counted on the posedge, or on the
   // negedge with count_negedge_p=1. Inputs change only between edges.
   task automatic w_cycle();
      #3 w_clk = 1'b1;
      #3 w_clk = 1'b0;
      #1;
   endtask

   task automatic r_cycle();
      #2 r_clk = 1'b1;
      #2 r_clk = 1'b0;
      #1;
   endtask

   // spend credits while they are available; return how many were spent
   function automatic longint limit();
      return initial_credits_lp + 4 * credits_per_token_lp + 16;
   endfunction

   // The spender decides after each r_ posedge whether to spend at the next
   // one, so r_dec_credit_i is never high while r_credits_avail_o is low.
   task automatic spend_all(output longint spent);
      spent = 0;
      r_dec = r_avail;
      while (r_dec && spent <= limit())
        begin
           #2 r_clk = 1'b1;
           spent++;
           #1 r_dec = r_avail;
           #1 r_clk = 1'b0;
           #1;
        end
      r_dec = 1'b0;
   endtask

   task automatic expect_spend(input longint expected, input string what);
      longint spent;
      spend_all(spent);
      if (spent != expected)
        $fatal(1, "[BSG_ERROR] %s: %s: spent %0d credits, expected %0d", name, what, spent, expected);
   endtask

   longint returned;

   initial
     begin
        name = $sformatf("max_tokens_p=%0d decimation=%0d extra_margin_p=%0d start_full_p=%0d async_w_reset=%0d negedge=%0d"
                         , max_tokens_p, lg_credit_to_token_decimation_p, extra_margin_p
                         , start_full_p, use_async_w_reset_p, count_negedge_p);
        done_o  = 1'b0;
        w_clk   = 1'b0;
        r_clk   = 1'b0;
        w_inc   = 1'b0;
        r_dec   = 1'b0;
        w_reset = 1'b0;
        r_reset = 1'b1;

        if (use_async_w_reset_p)
          begin
             // ASYNC RESET PROCEDURE: r_ reset high; pulse w_ reset with the
             // w_ clock still; four r_ clock posedges; release r_ reset.
             r_cycle();
             #1 w_reset = 1'b1;
             #1 w_reset = 1'b0;
             repeat (4) r_cycle();
             r_reset = 1'b0;
          end
        else
          begin
             // both resets high; a w_ clock edge, then four r_ clock posedges
             w_reset = 1'b1;
             repeat (2) w_cycle();
             repeat (4) r_cycle();
             w_reset = 1'b0;
             r_reset = 1'b0;
          end

        repeat (2) w_cycle();
        repeat (4) r_cycle();
        expect_spend(initial_credits_lp, "after reset");

        returned = 0;
        for (int i = 0; i < rounds_p; i++)
          begin
             int n;
             n = 1 + (i % max_tokens_p);
             w_inc = 1'b1;
             repeat (n) w_cycle();
             w_inc = 1'b0;
             returned += n;
             // let the token count cross the synchronizers
             repeat (2) w_cycle();
             repeat (4) r_cycle();
             expect_spend(n * credits_per_token_lp, $sformatf("after %0d tokens returned in round %0d", n, i));
          end

        $display("%s: %0d credits after reset, and the right number after each of %0d returns"
                 , name, initial_credits_lp, rounds_p);
        done_o = 1'b1;
     end

endmodule

module test_bsg;

   localparam int num_checks_lp = 8;
   wire [num_checks_lp-1:0] done;

   // token counters of 3 to 6 bits
   bsg_async_credit_counter_reset_check #(.max_tokens_p(4), .lg_credit_to_token_decimation_p(0)) c0 (.done_o(done[0]));
   bsg_async_credit_counter_reset_check #(.max_tokens_p(3), .lg_credit_to_token_decimation_p(1), .start_full_p(0)) c1 (.done_o(done[1]));
   // as bsg_link_source_sync_upstream uses it
   bsg_async_credit_counter_reset_check #(.max_tokens_p(4), .lg_credit_to_token_decimation_p(3), .extra_margin_p(2)
                                          ,.use_async_w_reset_p(1)) c2 (.done_o(done[2]));
   bsg_async_credit_counter_reset_check #(.max_tokens_p(4), .lg_credit_to_token_decimation_p(3), .extra_margin_p(2)
                                          ,.use_async_w_reset_p(1), .count_negedge_p(1)) c3 (.done_o(done[3]));
   // a 32-bit token counter
   bsg_async_credit_counter_reset_check #(.max_tokens_p(1), .lg_credit_to_token_decimation_p(3), .extra_margin_p(31)) c4 (.done_o(done[4]));
   // 33-bit token counters
   bsg_async_credit_counter_reset_check #(.max_tokens_p(1), .lg_credit_to_token_decimation_p(0), .extra_margin_p(32)) c5 (.done_o(done[5]));
   bsg_async_credit_counter_reset_check #(.max_tokens_p(3), .lg_credit_to_token_decimation_p(2), .extra_margin_p(31)) c6 (.done_o(done[6]));
   bsg_async_credit_counter_reset_check #(.max_tokens_p(1), .lg_credit_to_token_decimation_p(0), .extra_margin_p(32)
                                          ,.start_full_p(0)) c7 (.done_o(done[7]));

   initial
     begin
        wait (&done);
        $display("[BSG_FINISH] bsg_async_credit_counter_reset: every counter gives the right number of credits");
        $finish;
     end

   initial
     begin
        #10000000;
        $fatal(1, "[BSG_ERROR] bsg_async_credit_counter_reset: timed out");
     end

endmodule
