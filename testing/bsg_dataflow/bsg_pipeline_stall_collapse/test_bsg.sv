`include "bsg_defines.sv"

// Self-checking test for bsg_pipeline_stall_collapse, driven through dut.sv:
// a three-stage datapath, d = c[31:16] + c[15:0] where c = a * b, built from
// bsg_pipeline_stall_collapse and bsg_dff_en_segmented.
//
// test_bsg runs one harness for each of the eight skip_p settings. Each
// harness drives random v_i, ready_and_i and global_stall_i, with a reset
// halfway through, and checks each cycle that:
//   - every output is the reference value for the next accepted input, so
//     no item is dropped, duplicated or reordered;
//   - a valid input is accepted exactly when global_stall_i is low and either
//     ready_and_i is high or a registered stage is empty;
//   - no more items are in flight than there are registered stages.
// At the end it drains the pipeline and checks that nothing is left.
//
// The consumer treats global_stall_i as stalling it too: it takes an output
// only when v_o & ready_and_i & ~global_stall_i. While global_stall_i is high
// the pipeline holds v_o (valid_o[0]) without advancing, so a consumer that
// ignored global_stall_i would take the same item again.

module harness #(parameter logic [2:0] skip_p = '0
                 , parameter logic [31:0] seed_p = 32'h1
                 , parameter int cycles_p = 4000
                 , parameter int drain_cycles_p = 10
                 )
  (input clk_i
   , output logic done_o
   );

  localparam int registered_stages_lp
    = 3 - (int'(skip_p[0]) + int'(skip_p[1]) + int'(skip_p[2]));
  localparam int sb_els_lp = 8;

  logic        reset_li, v_li, ready_li, stall_li;
  logic [31:0] a_li, b_li;
  wire         ready_lo, v_lo;
  wire  [15:0] data_lo;

  dut #(.stage_skip_p(skip_p)) d
    (.clk_i(clk_i)
     ,.reset_i(reset_li)
     ,.global_stall_i(stall_li)
     ,.v_i(v_li)
     ,.ready_and_o(ready_lo)
     ,.data_i({b_li, a_li})
     ,.v_o(v_lo)
     ,.data_o(data_lo)
     ,.ready_and_i(ready_li)
     );

  function automatic logic [15:0] model(input logic [31:0] a, input logic [31:0] b);
    logic [31:0] c;
    c = a * b;
    return c[31:16] + c[15:0];
  endfunction

  function automatic logic [31:0] xorshift(input logic [31:0] x);
    x = x ^ (x << 13);
    x = x ^ (x >> 17);
    x = x ^ (x << 5);
    return x;
  endfunction

  // Scoreboard: expected outputs of the accepted inputs, oldest at head.
  logic [15:0] sb_r [sb_els_lp-1:0];
  int          sb_head, sb_tail, sb_count;

  int          cycle;
  logic [31:0] rng;
  int          n_in, n_out, n_stall_offers, n_blocked, n_full;

  // Probabilities, in 16ths, of v_i, ready_and_i and global_stall_i.
  // The mode changes every 200 cycles.
  int          p_v, p_ready, p_stall;

  initial begin
    reset_li = 1'b1;
    v_li     = 1'b0;
    ready_li = 1'b0;
    stall_li = 1'b0;
    a_li     = '0;
    b_li     = '0;
    done_o   = 1'b0;
    sb_head  = 0;
    sb_tail  = 0;
    sb_count = 0;
    cycle    = 0;
    rng      = seed_p;
    n_in = 0; n_out = 0; n_stall_offers = 0; n_blocked = 0; n_full = 0;
  end

  // Drive the inputs on the falling edge.
  always @(negedge clk_i) begin
    cycle <= cycle + 1;

    rng = xorshift(rng);

    case ((cycle / 200) % 5)
      0: begin p_v = 15; p_ready = 15; p_stall = 0; end  // streaming
      1: begin p_v = 15; p_ready =  4; p_stall = 2; end  // back-pressure
      2: begin p_v =  4; p_ready = 15; p_stall = 2; end  // bubbles
      3: begin p_v =  8; p_ready =  8; p_stall = 4; end  // mixed
      default: begin p_v = 15; p_ready = 15; p_stall = 8; end  // frequent stalls
    endcase

    reset_li <= (cycle < 4) || (cycle >= cycles_p/2 && cycle < cycles_p/2 + 2);

    if (cycle < 4 || (cycle >= cycles_p/2 && cycle < cycles_p/2 + 2)) begin
      v_li     <= 1'b0;
      ready_li <= 1'b0;
      stall_li <= 1'b0;
    end else if (cycle < cycles_p) begin
      v_li     <= (rng[3:0]  < 4'(p_v));
      ready_li <= (rng[7:4]  < 4'(p_ready));
      stall_li <= (rng[11:8] < 4'(p_stall));
      a_li     <= xorshift(rng ^ 32'h5bd1_e995);
      b_li     <= xorshift(rng ^ 32'h1b87_3593);
    end else begin
      // drain
      v_li     <= 1'b0;
      ready_li <= 1'b1;
      stall_li <= 1'b0;
    end
  end

  // Check on the rising edge.
  always @(posedge clk_i) begin
    if (reset_li) begin
      sb_head  = 0;
      sb_tail  = 0;
      sb_count = 0;
    end else if (!done_o) begin
      if (v_li) begin
        if (ready_lo !== (~stall_li & (ready_li | (sb_count < registered_stages_lp)))) begin
          $display("[BSG_ERROR] skip_p=%b cycle %0d: ready_and_o=%b with global_stall_i=%b ready_and_i=%b and %0d of %0d registered stages full",
                   skip_p, cycle, ready_lo, stall_li, ready_li, sb_count, registered_stages_lp);
          $fatal(1);
        end
        if (!ready_lo && !stall_li)
          n_blocked++;
      end

      // Accept first, so that with every stage skipped an item can enter and
      // leave in the same cycle.
      if (v_li & ready_lo) begin
        sb_r[sb_tail] = model(a_li, b_li);
        sb_tail       = (sb_tail + 1) % sb_els_lp;
        sb_count++;
        n_in++;
      end

      if (v_lo & ready_li) begin
        if (stall_li)
          n_stall_offers++;
        else begin
          if (sb_count == 0) begin
            $display("[BSG_ERROR] skip_p=%b cycle %0d: output %h with no item in flight",
                     skip_p, cycle, data_lo);
            $fatal(1);
          end
          if (data_lo !== sb_r[sb_head]) begin
            $display("[BSG_ERROR] skip_p=%b cycle %0d: output %h, expected %h (item %0d)",
                     skip_p, cycle, data_lo, sb_r[sb_head], n_out);
            $fatal(1);
          end
          sb_head = (sb_head + 1) % sb_els_lp;
          sb_count--;
          n_out++;
        end
      end

      if (sb_count > registered_stages_lp) begin
        $display("[BSG_ERROR] skip_p=%b cycle %0d: %0d items in flight with %0d registered stages",
                 skip_p, cycle, sb_count, registered_stages_lp);
        $fatal(1);
      end
      if (registered_stages_lp > 0 && sb_count == registered_stages_lp)
        n_full++;

      if (cycle >= cycles_p + drain_cycles_p) begin
        if (sb_count != 0) begin
          $display("[BSG_ERROR] skip_p=%b: %0d items still in flight after draining",
                   skip_p, sb_count);
          $fatal(1);
        end
        if (n_out < cycles_p/8 || n_stall_offers == 0 || n_blocked == 0
            || (registered_stages_lp > 0 && n_full == 0)) begin
          $display("[BSG_ERROR] skip_p=%b: weak stimulus: %0d items, %0d stall offers, %0d blocked, %0d full",
                   skip_p, n_out, n_stall_offers, n_blocked, n_full);
          $fatal(1);
        end
        $display("[BSG_INFO] skip_p=%b: %0d items in order; %0d cycles offering an item under global_stall_i, %0d cycles back-pressured, %0d cycles full",
                 skip_p, n_out, n_stall_offers, n_blocked, n_full);
        done_o = 1'b1;
      end
    end
  end

endmodule

module test_bsg;

  wire clk;

  bsg_nonsynth_clock_gen #(.cycle_time_p(10)) cfg (.o(clk));

  localparam int n_configs_lp = 8;
  wire [n_configs_lp-1:0] done;

  for (genvar s = 0; s < n_configs_lp; s++) begin : cfg_s
    harness #(.skip_p(3'(s))
              ,.seed_p(32'h1234_5678 ^ (32'(s) * 32'h9e37_79b9))
              ) h
      (.clk_i(clk)
       ,.done_o(done[s])
       );
  end

  initial begin
    wait (&done);
    $display("[BSG_FINISH] bsg_pipeline_stall_collapse: all %0d skip_p settings pass", n_configs_lp);
    $finish;
  end

  initial begin
    #1000000;
    $display("[BSG_ERROR] timeout");
    $fatal(1);
  end

endmodule
