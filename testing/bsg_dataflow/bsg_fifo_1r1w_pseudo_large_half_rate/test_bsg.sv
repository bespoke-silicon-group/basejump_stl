`include "bsg_defines.sv"

// Checks the "Deque guarantees" paragraph of bsg_fifo_1r1w_pseudo_large's
// header comment, for the default early_yumi_p=1 and max_conflict_run_p
// fixed at 1: when v_i is never high on two consecutive cycles, and neither
// is yumi_i, the FIFO never reports empty while it holds data.
//
// A word is held from the cycle after it is accepted (v_i & ready_and_o)
// until it is dequeued (yumi_i). Instances with els_p = 2, 3, 4, 5 and 8 see
// the same v_i, data_i and reader patterns, and each sets
// yumi_i = reader ready & v_o. Each instance checks, every cycle:
//
// - when half-rate traffic is applied, v_o is high whenever a word is held;
// - every word dequeued is the oldest one held (no loss, reordering or
//   duplication).
//
// The test runs three phases:
//
// 1. Exhaustive: every pair of 12-cycle patterns for v_i and the reader in
//    which neither is high on two consecutive cycles (377 x 377 pairs). Each
//    pair starts from reset and is followed by no input and a reader that is
//    ready every other cycle, until every instance is empty.
// 2. Random half-rate: v_i and the reader each go high with a given
//    probability on cycles after a low cycle, for several pairs of
//    probabilities, without reset, so the FIFOs fill up and drain.
// 3. Random full-rate: as phase 2, but v_i and the reader may be high on
//    consecutive cycles. The FIFO may then report empty while it holds data,
//    as its header comment says, so only the order of the words is checked.

module check_pseudo_large
 #(parameter els_p   = 4
  ,parameter width_p = 16
  )
  (input               clk_i
  ,input               reset_i
  ,input               v_i
  ,input [width_p-1:0] data_i
  ,input               reader_ready_i
  ,input               check_empty_i
  );

  wire               ready_and_lo, v_lo;
  wire [width_p-1:0] data_lo;
  wire               yumi_li = reader_ready_i & v_lo;
  wire               enq_li  = v_i & ready_and_lo;

  bsg_fifo_1r1w_pseudo_large
   #(.width_p(width_p)
    ,.els_p  (els_p)
    ) dut
    (.clk_i      (clk_i)
    ,.reset_i    (reset_i)
    ,.data_i     (data_i)
    ,.v_i        (v_i)
    ,.ready_and_o(ready_and_lo)
    ,.v_o        (v_lo)
    ,.data_o     (data_lo)
    ,.yumi_i     (yumi_li)
    );

  // the words held, oldest at head
  localparam model_els_lp = 32;
  logic [width_p-1:0] model [model_els_lp];
  int head = 0, held = 0;
  int false_empty = 0, mismatches = 0, words = 0;

  always_ff @(posedge clk_i)
    if (reset_i)
      begin
        head <= 0;
        held <= 0;
      end
    else
      begin
        if (check_empty_i & ~v_lo & (held != 0))
          begin
            false_empty <= false_empty + 1;
            if (false_empty < 4)
              $display("[BSG_ERROR] els_p=%0d t=%0t: v_o is low while the FIFO holds %0d word(s)"
                       , els_p, $time, held);
          end

        if (yumi_li & ((held == 0) | (data_lo !== model[head])))
          begin
            mismatches <= mismatches + 1;
            if (mismatches < 4)
              $display("[BSG_ERROR] els_p=%0d t=%0t: dequeued %h, expected %h (%0d word(s) held)"
                       , els_p, $time, data_lo, model[head], held);
          end

        if (enq_li)
          model[(head + held) % model_els_lp] <= data_i;

        head  <= (head + yumi_li) % model_els_lp;
        held  <= held + int'(enq_li) - int'(yumi_li);
        words <= words + int'(yumi_li);
      end

endmodule

module test_bsg;

  localparam width_lp     = 16;
  localparam pattern_lp   = 12;
  localparam drain_max_lp = 64;
  localparam random_lp    = 40000; // cycles per pair of probabilities

  wire clk;
  bsg_nonsynth_clock_gen #(.cycle_time_p(10)) clock_gen (.o(clk));

  logic                reset_r       = 1'b1;
  logic                v_r           = 1'b0;
  logic                ready_r       = 1'b0;
  logic                check_empty_r = 1'b1;
  logic [width_lp-1:0] data_r        = '0;

  check_pseudo_large #(.els_p(2), .width_p(width_lp)) e2
    (.clk_i(clk), .reset_i(reset_r), .v_i(v_r), .data_i(data_r)
    ,.reader_ready_i(ready_r), .check_empty_i(check_empty_r));
  check_pseudo_large #(.els_p(3), .width_p(width_lp)) e3
    (.clk_i(clk), .reset_i(reset_r), .v_i(v_r), .data_i(data_r)
    ,.reader_ready_i(ready_r), .check_empty_i(check_empty_r));
  check_pseudo_large #(.els_p(4), .width_p(width_lp)) e4
    (.clk_i(clk), .reset_i(reset_r), .v_i(v_r), .data_i(data_r)
    ,.reader_ready_i(ready_r), .check_empty_i(check_empty_r));
  check_pseudo_large #(.els_p(5), .width_p(width_lp)) e5
    (.clk_i(clk), .reset_i(reset_r), .v_i(v_r), .data_i(data_r)
    ,.reader_ready_i(ready_r), .check_empty_i(check_empty_r));
  check_pseudo_large #(.els_p(8), .width_p(width_lp)) e8
    (.clk_i(clk), .reset_i(reset_r), .v_i(v_r), .data_i(data_r)
    ,.reader_ready_i(ready_r), .check_empty_i(check_empty_r));

  wire all_empty = (e2.held == 0) & (e3.held == 0) & (e4.held == 0)
                 & (e5.held == 0) & (e8.held == 0);

  // xorshift32, so that every simulator sees the same traffic
  logic [31:0] rng = 32'h2545f491;
  function automatic logic [31:0] next_rng(logic [31:0] x);
    x = x ^ (x << 13);
    x = x ^ (x >> 17);
    x = x ^ (x << 5);
    return x;
  endfunction

  // returns 1 with probability percent/100
  task automatic coin(input int percent, output logic heads);
    rng   = next_rng(rng);
    heads = ((rng % 100) < percent);
  endtask

  wire [31:0] false_empty = e2.false_empty + e3.false_empty + e4.false_empty
                          + e5.false_empty + e8.false_empty;

  int unsigned pats [$];
  int drain_failures = 0;

  task automatic random_phase(input int pv, input int pr, input bit half_rate);
    logic v, r;
    for (int c = 0; c < random_lp; c++)
      begin
        coin(pv, v);
        coin(pr, r);
        v_r     <= v & ~(half_rate & v_r);
        ready_r <= r & ~(half_rate & ready_r);
        data_r  <= data_r + 1'b1;
        @(posedge clk);
      end
  endtask

  initial
    begin
      int errors, words;

      for (int unsigned p = 0; p < (1 << pattern_lp); p++)
        if ((p & (p >> 1)) == 0)
          pats.push_back(p);

      repeat (4) @(posedge clk);

      // Phase 1: exhaustive half-rate patterns from reset
      for (int a = 0; a < pats.size(); a++)
        for (int b = 0; b < pats.size(); b++)
          begin
            int unsigned pv, pr;
            pv = pats[a];
            pr = pats[b];
            reset_r <= 1'b1;
            v_r     <= 1'b0;
            ready_r <= 1'b0;
            @(posedge clk);
            reset_r <= 1'b0;
            for (int c = 0; c < pattern_lp; c++)
              begin
                v_r     <= pv[c];
                ready_r <= pr[c];
                data_r  <= data_r + 1'b1;
                @(posedge clk);
              end
            v_r <= 1'b0;
            for (int c = 0; (c < drain_max_lp) & ~all_empty; c++)
              begin
                ready_r <= c[0];
                @(posedge clk);
              end
            if (~all_empty)
              begin
                drain_failures++;
                if (drain_failures <= 4)
                  $display("[BSG_ERROR] v_i pattern %b, reader pattern %b: words still held after %0d cycles"
                           , pattern_lp'(pv), pattern_lp'(pr), drain_max_lp);
              end
          end
      $display("phase 1: %0d pairs of half-rate patterns, %0d false empty cycles so far"
               , pats.size() * pats.size(), false_empty);

      // Phase 2: random half-rate traffic
      reset_r <= 1'b1;
      v_r     <= 1'b0;
      ready_r <= 1'b0;
      @(posedge clk);
      reset_r <= 1'b0;
      random_phase(100, 100, 1'b1);
      random_phase(100,  60, 1'b1);
      random_phase( 60, 100, 1'b1);
      random_phase( 80,  80, 1'b1);
      random_phase( 50,  50, 1'b1);
      random_phase(100,  20, 1'b1);
      random_phase( 20, 100, 1'b1);
      $display("phase 2: random half-rate traffic, %0d false empty cycles so far", false_empty);

      // Phase 3: random traffic at any rate; check the order of words only
      check_empty_r <= 1'b0;
      random_phase(100, 100, 1'b0);
      random_phase( 50, 100, 1'b0);
      random_phase(100,  50, 1'b0);
      random_phase( 50,  50, 1'b0);
      random_phase( 90,  30, 1'b0);
      random_phase( 30,  90, 1'b0);
      $display("phase 3: random full-rate traffic done");

      // drain
      v_r     <= 1'b0;
      ready_r <= 1'b1;
      repeat (drain_max_lp) @(posedge clk);
      if (~all_empty)
        begin
          drain_failures++;
          $display("[BSG_ERROR] words still held at the end of the test");
        end

      $display("false empty cycles (els_p 2 3 4 5 8): %0d %0d %0d %0d %0d"
               , e2.false_empty, e3.false_empty, e4.false_empty, e5.false_empty, e8.false_empty);
      $display("wrong words (els_p 2 3 4 5 8): %0d %0d %0d %0d %0d"
               , e2.mismatches, e3.mismatches, e4.mismatches, e5.mismatches, e8.mismatches);
      errors = e2.false_empty + e3.false_empty + e4.false_empty + e5.false_empty + e8.false_empty
             + e2.mismatches  + e3.mismatches  + e4.mismatches  + e5.mismatches  + e8.mismatches
             + drain_failures;
      words  = e2.words + e3.words + e4.words + e5.words + e8.words;
      if (errors != 0)
        $fatal(1, "[BSG_ERROR] bsg_fifo_1r1w_pseudo_large: %0d errors", errors);
      $display("[BSG_FINISH] bsg_fifo_1r1w_pseudo_large: no false empty and all %0d words in order", words);
      $finish;
    end

endmodule
