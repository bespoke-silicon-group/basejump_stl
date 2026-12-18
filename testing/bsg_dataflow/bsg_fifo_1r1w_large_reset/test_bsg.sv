// Check that bsg_fifo_1r1w_large is empty after a reset, whatever it was
// doing when the reset began and however long the reset lasts.
//
// Each checker fills a FIFO, starts to drain it, and asserts reset in a
// cycle in which the FIFO moves two words from its 1RW memory to its two
// small FIFOs (big_deq is 1). It tries the first three such cycles, with
// resets of one and two cycles. After each reset the FIFO must present
// nothing until a new word arrives, must accept at least els_p words, and
// must then return exactly those words in order. A random phase follows,
// with random valids, readies and resets.
//
// Words carry sequence numbers that keep counting across resets, so a word
// left over from before a reset can never match the scoreboard.

`include "bsg_defines.sv"

module bsg_fifo_1r1w_large_reset_check
  #(parameter `BSG_INV_PARAM(els_p)
    , parameter width_p         = 16
    , parameter random_cycles_p = 5000
    )
   (input          clk_i
    , output logic done_o
    );

   logic reset_r, prod_v_r, cons_ready_r;

   // scoreboard: the FIFO should hold words next_out_r .. next_in_r-1
   logic [width_p-1:0] next_in_r, next_out_r;
   wire  [width_p-1:0] stored = next_in_r - next_out_r;

   wire                v_li    = prod_v_r & ~reset_r;
   wire                ready_and_lo, v_lo;
   wire [width_p-1:0]  data_lo;
   wire                yumi_li = v_lo & cons_ready_r & ~reset_r;

   bsg_fifo_1r1w_large #(.width_p(width_p)
                         ,.els_p(els_p)
                         ) dut
     (.clk_i      (clk_i)
      ,.reset_i   (reset_r)

      ,.data_i    (next_in_r)
      ,.v_i       (v_li)
      ,.ready_and_o(ready_and_lo)

      ,.v_o       (v_lo)
      ,.data_o    (data_lo)
      ,.yumi_i    (yumi_li)
      );

   // what the checker was doing, for error messages
   string phase;
   int    resets;

   always @(posedge clk_i)
     if (reset_r)
       // a reset discards everything the FIFO held
       next_out_r <= next_in_r;
     else
       begin
          if (v_lo)
            if (stored == 0)
              $fatal(1, "[BSG_ERROR] els_p=%0d, %s: the FIFO is empty but presents word %0d"
                     , els_p, phase, data_lo);
            else if (data_lo !== next_out_r)
              $fatal(1, "[BSG_ERROR] els_p=%0d, %s: the FIFO presents word %0d, expected %0d"
                     , els_p, phase, data_lo, next_out_r);

          if (v_li & ready_and_lo)
            next_in_r <= next_in_r + 1'b1;

          if (yumi_li)
            next_out_r <= next_out_r + 1'b1;
       end

   // All stimulus changes on the falling edge.

   // hold reset for the given number of rising edges
   task automatic do_reset(input int cycles);
      reset_r = 1'b1;
      repeat (cycles) @(negedge clk_i);
      reset_r = 1'b0;
   endtask

   // offer words with the consumer stalled until the FIFO has refused them
   // for 8 cycles in a row, then check that it took at least els_p
   task automatic fill();
      int refused;
      refused      = 0;
      prod_v_r     = 1'b1;
      cons_ready_r = 1'b0;
      while (refused < 8)
        begin
           @(negedge clk_i);
           refused = ready_and_lo ? 0 : refused + 1;
        end
      prod_v_r = 1'b0;
      if (stored < els_p)
        $fatal(1, "[BSG_ERROR] els_p=%0d, %s: the FIFO refuses words while holding only %0d"
               , els_p, phase, stored);
   endtask

   // take every word, then check the FIFO stays empty for 16 cycles
   task automatic drain();
      int cycles;
      cycles       = 0;
      prod_v_r     = 1'b0;
      cons_ready_r = 1'b1;
      while (stored != 0)
        begin
           @(negedge clk_i);
           cycles++;
           if (cycles > 4*els_p + 64)
             $fatal(1, "[BSG_ERROR] els_p=%0d, %s: %0d words never came out"
                    , els_p, phase, stored);
        end
      repeat (16) @(negedge clk_i);
   endtask

   initial
     begin
        done_o       = 1'b0;
        reset_r      = 1'b1;
        prod_v_r     = 1'b0;
        cons_ready_r = 1'b0;
        next_in_r    = '0;
        next_out_r   = '0;
        phase        = "initial reset";
        resets       = 0;

        @(negedge clk_i);
        do_reset(4);

        // Reset in each of the first three cycles of a drain with big_deq,
        // or in as many as there are, with resets of one and two cycles.
        for (int len = 1; len <= 2; len++)
          for (int k = 1; k <= 3; k++)
            begin
               int seen;
               phase = $sformatf("reset of %0d cycle(s) in big_deq cycle %0d", len, k);
               fill();

               // drain until the k-th cycle with big_deq
               seen         = 0;
               cons_ready_r = 1'b1;
               forever
                 begin
                    if (dut.big_deq)
                      seen++;
                    if (seen == k || stored == 0)
                      break;
                    @(negedge clk_i);
                 end

               if (seen < k)
                 begin
                    if (k == 1)
                      $fatal(1, "[BSG_ERROR] els_p=%0d: the FIFO drained without moving words from its 1RW memory"
                             , els_p);
                    drain();
                    continue;
                 end

               // reset in that cycle
               do_reset(len);
               resets++;

               // the consumer stays ready, so the scoreboard sees any word presented
               phase = $sformatf("after a reset of %0d cycle(s) in big_deq cycle %0d", len, k);
               repeat (16) @(negedge clk_i);

               fill();
               drain();
            end

        phase = "random traffic";
        for (int i = 0; i < random_cycles_p; i++)
          begin
             prod_v_r     = ($urandom % 4) != 0;
             cons_ready_r = ($urandom % 3) != 0;
             if (($urandom % 128) == 0)
               do_reset(1 + ($urandom % 2));
             else
               @(negedge clk_i);
          end
        drain();

        $display("els_p=%0d: empty after %0d resets in big_deq cycles, and correct through %0d random cycles"
                 , els_p, resets, random_cycles_p);
        done_o = 1'b1;
     end

endmodule

module test_bsg;

   wire clk;

   bsg_nonsynth_clock_gen #(.cycle_time_p(10)) clock_gen (.o(clk));

   localparam int num_checks_lp = 4;
   wire [num_checks_lp-1:0] done;

   bsg_fifo_1r1w_large_reset_check #(.els_p(2))  els_2  (.clk_i(clk), .done_o(done[0]));
   bsg_fifo_1r1w_large_reset_check #(.els_p(4))  els_4  (.clk_i(clk), .done_o(done[1]));
   bsg_fifo_1r1w_large_reset_check #(.els_p(6))  els_6  (.clk_i(clk), .done_o(done[2]));
   bsg_fifo_1r1w_large_reset_check #(.els_p(16)) els_16 (.clk_i(clk), .done_o(done[3]));

   initial
     begin
        wait (&done);
        $display("[BSG_FINISH] bsg_fifo_1r1w_large_reset: els_p = 2, 4, 6 and 16 are empty after every reset");
        $finish;
     end

   initial
     begin
        #10000000;
        $fatal(1, "[BSG_ERROR] bsg_fifo_1r1w_large_reset: timed out");
     end

endmodule
