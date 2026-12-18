// Self-checking test of bsg_round_robin_2_to_2.
//
// The producer offers its words in order, either one word on lane 0 or
// two words on lanes 0 and 1. Lane 1 is never valid without lane 0, as
// the header describes. ready_i is not constrained. Words are numbered
// from 0 after each reset, so word k must leave on output k mod 2, and
// each output must receive its words in order.
//
// In every cycle the test checks that:
// - lane 1 is not accepted unless lane 0 is accepted too;
// - lane 0 is accepted whenever the output its word goes to is ready,
//   and lane 1 whenever both outputs are ready;
// - every accepted word leaves on one output in the same cycle, and
//   no other word leaves (no loss and no duplication);
// - each output receives its words in order, with the right data.
//
// The directed phase replays the counterexample found by formal
// verification (both lanes valid, only lane 1's output ready), for both
// values of the round-robin state, and the cases in which lane 0 goes
// alone. The random phase drives random valids and random readies.

module test();

  localparam width_lp = 16;
  localparam random_cycles_lp = 20000;

  logic clk = 1'b0;
  always #5 clk = ~clk;

  logic                  reset;
  logic [2*width_lp-1:0] data_i;
  logic [1:0]            v_i, ready_i;
  wire  [1:0]            ready_o, v_o;
  wire  [2*width_lp-1:0] data_o;

  bsg_round_robin_2_to_2 #(.width_p(width_lp)) dut
    (.clk_i   (clk)
     ,.reset_i(reset)
     ,.data_i (data_i)
     ,.v_i    (v_i)
     ,.ready_o(ready_o)
     ,.data_o (data_o)
     ,.v_o    (v_o)
     ,.ready_i(ready_i)
     );

  // producer: the words on offer on each lane, and the next new word
  logic [width_lp-1:0] lane0_word, lane1_word, next_word;

  // checker: the word each output expects next, and the number of words
  // accepted, whose parity says which output the next word goes to
  logic [1:0][width_lp-1:0] expected;
  int accepted;

  string phase;
  int    phase_cycle, errors, phase_errors, hits, lane1_alone;

  function automatic logic [width_lp-1:0] out_word(input int t);
    return data_o[t*width_lp+:width_lp];
  endfunction

  task automatic error(input string msg);
    errors++;
    phase_errors++;
    if (phase_errors <= 4)
      $display("[BSG_ERROR] %s cycle %0d: %s", phase, phase_cycle, msg);
  endtask

  task automatic start_phase(input string name);
    phase        = name;
    phase_cycle  = 0;
    phase_errors = 0;
    hits         = 0;
    lane1_alone  = 0;
    lane0_word   = 0;
    lane1_word   = 1;
    next_word    = 2;
    expected     = {width_lp'(1), width_lp'(0)};
    accepted     = 0;
    v_i          = 2'b00;
    ready_i      = 2'b00;
    data_i       = '0;
    reset        = 1'b1;
    @(posedge clk); #1;
    reset        = 1'b0;
  endtask

  task automatic end_phase();
    $display("%s phase: %0d cycles, %0d words accepted, %0d errors", phase, phase_cycle, accepted, phase_errors);
    $display("  cycles with both lanes valid and only lane 1's output ready: %0d", hits);
    $display("  cycles in which lane 1 was accepted without lane 0: %0d", lane1_alone);
  endtask

  // one clock cycle with valids v and readies r
  task automatic cycle(input logic [1:0] v, input logic [1:0] r);
    logic [1:0] in_xfer, out_xfer, want;
    int head, n_in, n_out;

    phase_cycle++;
    v_i     = v;
    ready_i = r;
    data_i  = {lane1_word, lane0_word};
    #1;

    head     = accepted % 2;
    in_xfer  = v_i & ready_o;
    out_xfer = v_o & ready_i;
    n_in     = $countones(in_xfer);
    n_out    = $countones(out_xfer);
    want     = {v_i[1] & v_i[0] & ready_i[0] & ready_i[1], v_i[0] & ready_i[head]};

    if (v_i == 2'b11 && !ready_i[head] && ready_i[1-head])
      hits++;

    if ((^{ready_o, v_o}) === 1'bx)
      error($sformatf("ready_o=%b v_o=%b after reset", ready_o, v_o));

    if (in_xfer == 2'b10) begin
      lane1_alone++;
      error($sformatf("word %0d on lane 1 was accepted but word %0d on lane 0 was not (ready_i=%b)"
                      , lane1_word, lane0_word, ready_i));
    end
    else if (in_xfer != want)
      error($sformatf("accepted lanes %b, expected %b (v_i=%b ready_i=%b, next word goes to output %0d)"
                      , in_xfer, want, v_i, ready_i, head));

    if (n_in != n_out)
      error($sformatf("%0d words accepted but %0d delivered (v_i=%b ready_o=%b v_o=%b ready_i=%b)"
                      , n_in, n_out, v_i, ready_o, v_o, ready_i));

    if (out_xfer == 2'b11 && out_word(0) === out_word(1))
      error($sformatf("word %0d delivered on both outputs", out_word(0)));

    for (int t = 0; t < 2; t++)
      if (out_xfer[t]) begin
        if (!((in_xfer[0] && out_word(t) === lane0_word) || (in_xfer[1] && out_word(t) === lane1_word)))
          error($sformatf("output %0d received word %0d, which was not accepted in this cycle"
                          , t, out_word(t)));
        if (out_word(t) !== expected[t]) begin
          error($sformatf("output %0d received word %0d, expected word %0d", t, out_word(t), expected[t]));
          expected[t] = out_word(t);
        end
        expected[t] += 2;
      end

    accepted += n_in;

    // the producer offers the oldest words not yet accepted
    case (in_xfer)
      2'b11: begin lane0_word = next_word; lane1_word = next_word + 1'b1; next_word += 2; end
      2'b01: begin lane0_word = lane1_word; lane1_word = next_word; next_word += 1; end
      2'b10: begin lane1_word = next_word; next_word += 1; end
      default: ;
    endcase

    @(posedge clk); #1;
  endtask

  logic [31:0] rng;
  int          seed;

  initial begin
    if (!$value$plusargs("seed=%d", seed))
      seed = 1;
    rng = (seed == 0) ? 32'd1 : seed;
    errors = 0;

    // Directed phase. The comments give the words on offer on lanes 0 and 1,
    // and the outputs they should go to.
    start_phase("directed");
    cycle(2'b11, 2'b10); // words 0, 1 to outputs 0, 1; output 0 not ready: nothing moves
    cycle(2'b11, 2'b11); // words 0, 1 to outputs 0, 1
    cycle(2'b01, 2'b11); // word 2 to output 0
    cycle(2'b11, 2'b01); // words 3, 4 to outputs 1, 0; output 1 not ready: nothing moves
    cycle(2'b11, 2'b11); // words 3, 4 to outputs 1, 0
    cycle(2'b01, 2'b10); // word 5 to output 1
    cycle(2'b11, 2'b01); // words 6, 7 to outputs 0, 1; only word 6 moves
    cycle(2'b11, 2'b10); // words 7, 8 to outputs 1, 0; only word 7 moves
    cycle(2'b00, 2'b11);
    if (accepted != 8)
      error($sformatf("%0d words accepted, expected 8", accepted));
    end_phase();

    // Random phase. v_i is 00, 01 or 11; ready_i is any value.
    start_phase("random");
    for (int i = 0; i < random_cycles_lp; i++) begin : rand_cycle
      logic [1:0] v;
      rng ^= rng << 13; rng ^= rng >> 17; rng ^= rng << 5;
      case (rng[1:0])
        2'b00:   v = 2'b00;
        2'b01:   v = 2'b01;
        default: v = 2'b11;
      endcase
      cycle(v, rng[3:2]);
    end
    if (hits == 0)
      error("no cycle had both lanes valid and only lane 1's output ready");
    end_phase();

    if (errors != 0)
      $fatal(1, "[BSG_ERROR] bsg_round_robin_2_to_2: %0d errors", errors);
    $display("[BSG_FINISH] bsg_round_robin_2_to_2: words kept their order, none lost or duplicated (seed %0d)"
             , seed);
    $finish;
  end

endmodule
