// Check bsg_scheduler_dataflow against a reference model of its entries. The
// model records, for each entry, whether it holds an operation, which of
// that operation's source tags have not yet been woken up, and which wakeup
// ports woke up each source in the previous cycle. Every cycle, the test
// checks that an insertion is accepted exactly when an entry is free, that
// the offered entry is free, that an operation is selected exactly when some
// entry is ready, and only from a ready entry, that selected_bypass_o names
// the port that woke up each of its sources in the previous cycle, and that
// selected_src_tags_o returns the tags it was inserted with. It covers three
// configurations, with random stimulus and a mid-run reset.
//
// A wakeup in the cycle of an insertion applies to the inserted operation. A
// tag is on at most one wakeup port in a cycle. The stimulus comes from the
// test's own random numbers, so every simulator runs the same cycles.
`include "bsg_defines.sv"

module scheduler_dataflow_checker
  #(parameter els_p = 4
    , parameter src_tags_p = 2
    , parameter wakeup_tags_p = 2
    , parameter tag_width_p = 3
    , parameter cycles_p = 1000
    , parameter seed_p = 1
    )
  (input clk_i
   , output bit done_o = 1'b0
   , output int errors_o = 0
   , output int accepted_o = 0
   , output int rejected_o = 0
   , output int selected_o = 0
   , output int woken_o = 0
   );

  bit reset = 1'b1, insert_v = 1'b0;
  bit [src_tags_p-1:0] insert_src_tags_v = '0;
  bit [src_tags_p-1:0][tag_width_p-1:0] insert_src_tags = '0;
  bit [wakeup_tags_p-1:0] wakeup_tags_v = '0;
  bit [wakeup_tags_p-1:0][tag_width_p-1:0] wakeup_tags = '0;

  logic insert_src_yumi, sel_v;
  logic [els_p-1:0] alloc_one_hot, sel_one_hot;
  logic [src_tags_p-1:0][wakeup_tags_p-1:0] sel_bypass;
  logic [src_tags_p-1:0][tag_width_p-1:0] sel_src_tags;

  bsg_scheduler_dataflow #(.els_p(els_p)
                          ,.src_tags_p(src_tags_p)
                          ,.wakeup_tags_p(wakeup_tags_p)
                          ,.tag_width_p(tag_width_p)) dut
    (.clk_i(clk_i)
     ,.reset_i(reset)
     ,.insert_v_i(insert_v)
     ,.insert_src_tags_v_i(insert_src_tags_v)
     ,.insert_src_tags_i(insert_src_tags)
     ,.insert_src_yumi_o(insert_src_yumi)
     ,.insert_allocated_id_one_hot_o(alloc_one_hot)
     ,.wakeup_tags_v_i(wakeup_tags_v)
     ,.wakeup_tags_i(wakeup_tags)
     ,.selected_operation_one_hot_o(sel_one_hot)
     ,.selected_operation_v_o(sel_v)
     ,.selected_bypass_o(sel_bypass)
     ,.selected_src_tags_o(sel_src_tags));

  string config_lp;
  initial config_lp = $sformatf("els_p=%0d src_tags_p=%0d wakeup_tags_p=%0d tag_width_p=%0d"
                                , els_p, src_tags_p, wakeup_tags_p, tag_width_p);

  // The reference model.
  bit active [els_p];
  bit waiting [els_p][src_tags_p];
  bit [tag_width_p-1:0] tags [els_p][src_tags_p];
  bit [wakeup_tags_p-1:0] woken_by [els_p][src_tags_p];
  bit just_inserted [els_p];   // written in the previous cycle
  bit ready_before [els_p];    // ready in the previous cycle, and not selected
  int woken_at_insert = 0, bypassed_at_insert = 0, bypassed_waiting = 0, selected_late = 0;

  int unsigned rnd_r = seed_p;

  // the next random number; the same in every simulator
  function automatic int unsigned rnd();
    rnd_r ^= rnd_r << 13;
    rnd_r ^= rnd_r >> 17;
    rnd_r ^= rnd_r << 5;
    return rnd_r >> 4;
  endfunction

  function automatic bit ready(int e);
    ready = active[e];
    for (int k = 0; k < src_tags_p; k++)
      ready &= !waiting[e][k];
  endfunction

  // the wakeup ports that carry a tag in this cycle
  function automatic bit [wakeup_tags_p-1:0] ports_with(bit [tag_width_p-1:0] tag);
    for (int j = 0; j < wakeup_tags_p; j++)
      ports_with[j] = wakeup_tags_v[j] && wakeup_tags[j] == tag;
  endfunction

  task automatic error(string message);
    errors_o++;
    if (errors_o <= 5)
      $display("[BSG_ERROR] %s: %s", config_lp, message);
  endtask

  task automatic step(input bit do_reset);
    bit any_free, any_ready, accept;
    logic [els_p-1:0] alloc_q, sel_q;

    @(negedge clk_i);
    reset = do_reset;
    insert_v = 1'(rnd());
    insert_src_tags_v = src_tags_p'(rnd());
    for (int k = 0; k < src_tags_p; k++)
      insert_src_tags[k] = tag_width_p'(rnd());
    wakeup_tags_v = wakeup_tags_p'(rnd());
    for (int j = 0; j < wakeup_tags_p; j++)
      wakeup_tags[j] = tag_width_p'(rnd());
    // a tag is on at most one wakeup port
    for (int j = 1; j < wakeup_tags_p; j++)
      for (int i = 0; i < j; i++)
        if (wakeup_tags_v[i] && wakeup_tags[i] == wakeup_tags[j])
          wakeup_tags_v[j] = 1'b0;

    #1;
    any_free = 1'b0;
    any_ready = 1'b0;
    for (int e = 0; e < els_p; e++) begin
      any_free |= !active[e];
      any_ready |= ready(e);
    end
    alloc_q = alloc_one_hot;
    sel_q = sel_one_hot;
    accept = !do_reset && insert_v && insert_src_yumi === 1'b1;

    if (!do_reset) begin
      if (insert_src_yumi !== (insert_v && any_free))
        error($sformatf("insert_v_i=%b with a free entry=%b, but insert_src_yumi_o=%b"
                        , insert_v, any_free, insert_src_yumi));
      if (any_free && !$onehot(alloc_q))
        error($sformatf("insert_allocated_id_one_hot_o=%b is not one-hot", alloc_q));
      for (int e = 0; e < els_p; e++)
        if (any_free && alloc_q[e] === 1'b1 && active[e])
          error($sformatf("insert_allocated_id_one_hot_o=%b offers entry %0d, which is in use"
                          , alloc_q, e));
      if (!$onehot0(sel_q))
        error($sformatf("selected_operation_one_hot_o=%b has more than one bit set", sel_q));
      if (sel_v !== any_ready)
        error($sformatf("an entry is ready=%b, but selected_operation_v_o=%b"
                        , any_ready, sel_v));
      if (sel_v !== (|sel_q))
        error($sformatf("selected_operation_v_o=%b, but selected_operation_one_hot_o=%b", sel_v, sel_q));
      for (int e = 0; e < els_p; e++)
        if (sel_q[e] === 1'b1) begin
          if (!ready(e))
            error($sformatf("selected_operation_one_hot_o=%b selects entry %0d, which is not ready"
                            , sel_q, e));
          else begin
            if (ready_before[e]) selected_late++;
            for (int k = 0; k < src_tags_p; k++) begin
              if (sel_bypass[k] !== woken_by[e][k])
                error($sformatf("selected_bypass_o[%0d]=%b for entry %0d, but ports %b woke it up in the previous cycle"
                                , k, sel_bypass[k], e, woken_by[e][k]));
              if (woken_by[e][k] != '0) begin
                if (just_inserted[e]) bypassed_at_insert++;
                else                  bypassed_waiting++;
              end
              if (sel_src_tags[k] !== tags[e][k])
                error($sformatf("selected_src_tags_o[%0d]=%b for entry %0d, which was inserted with %b"
                                , k, sel_src_tags[k], e, tags[e][k]));
            end
          end
        end
      if (sel_v !== 1'b1 && sel_bypass !== '0)
        error($sformatf("no operation is selected, but selected_bypass_o=%b", sel_bypass));
      if (sel_v !== 1'b1 && sel_src_tags !== '0)
        error($sformatf("no operation is selected, but selected_src_tags_o=%b", sel_src_tags));
      if (accept) accepted_o++;
      if (insert_v && !any_free) rejected_o++;
      if (sel_v === 1'b1) selected_o++;
    end

    @(posedge clk_i);
    #1;
    for (int e = 0; e < els_p; e++) begin
      ready_before[e] = !do_reset && ready(e) && sel_q[e] !== 1'b1;
      just_inserted[e] = !do_reset && accept && alloc_q[e] === 1'b1;
      if (do_reset) begin
        active[e] = 1'b0;
        for (int k = 0; k < src_tags_p; k++) begin
          waiting[e][k] = 1'b0;
          woken_by[e][k] = '0;
        end
      end
      else if (accept && alloc_q[e] === 1'b1) begin
        active[e] = 1'b1;
        for (int k = 0; k < src_tags_p; k++) begin
          tags[e][k] = insert_src_tags[k];
          woken_by[e][k] = insert_src_tags_v[k] ? ports_with(tags[e][k]) : '0;
          waiting[e][k] = insert_src_tags_v[k] && woken_by[e][k] == '0;
          if (woken_by[e][k] != '0) begin
            woken_o++;
            woken_at_insert++;
          end
        end
      end
      else begin
        if (sel_q[e] === 1'b1)
          active[e] = 1'b0;
        for (int k = 0; k < src_tags_p; k++) begin
          woken_by[e][k] = waiting[e][k] ? ports_with(tags[e][k]) : '0;
          if (woken_by[e][k] != '0) begin
            waiting[e][k] = 1'b0;
            woken_o++;
          end
        end
      end
    end
  endtask

  initial begin
    step(1'b1);
    step(1'b1);
    for (int cycle = 0; cycle < cycles_p; cycle++)
      step(cycle == cycles_p / 2);
    // every kind of event must happen: a wakeup at insertion and one while
    // waiting, a bypass after each, and a selection later than the cycle
    // after the wakeup
    if (accepted_o == 0 || rejected_o == 0 || selected_o == 0
        || woken_at_insert == 0 || woken_o == woken_at_insert
        || bypassed_at_insert == 0 || bypassed_waiting == 0 || selected_late == 0)
      error($sformatf("weak stimulus: %0d accepted, %0d rejected, %0d selected (%0d late), %0d woken (%0d at insertion), %0d bypassed (%0d at insertion)"
                      , accepted_o, rejected_o, selected_o, selected_late, woken_o, woken_at_insert
                      , bypassed_at_insert + bypassed_waiting, bypassed_at_insert));
    $display("%s: %0d accepted, %0d rejected, %0d selected (%0d late), %0d sources woken (%0d at insertion), %0d bypassed (%0d at insertion), %0d errors"
             , config_lp, accepted_o, rejected_o, selected_o, selected_late, woken_o, woken_at_insert
             , bypassed_at_insert + bypassed_waiting, bypassed_at_insert, errors_o);
    done_o = 1'b1;
  end
endmodule

module test_bsg;
  localparam cases_lp = 3;
  wire clk;
  wire [cases_lp-1:0] done;
  wire [31:0] errors [cases_lp], accepted [cases_lp], rejected [cases_lp];
  wire [31:0] selected [cases_lp], woken [cases_lp];

  bsg_nonsynth_clock_gen #(.cycle_time_p(20)) clock_gen (.o(clk));

  scheduler_dataflow_checker #(.els_p(4), .src_tags_p(2), .wakeup_tags_p(2)
                              ,.tag_width_p(3), .seed_p(1)) c0
    (.clk_i(clk), .done_o(done[0]), .errors_o(errors[0]), .accepted_o(accepted[0])
     ,.rejected_o(rejected[0]), .selected_o(selected[0]), .woken_o(woken[0]));

  scheduler_dataflow_checker #(.els_p(3), .src_tags_p(3), .wakeup_tags_p(1)
                              ,.tag_width_p(2), .seed_p(2)) c1
    (.clk_i(clk), .done_o(done[1]), .errors_o(errors[1]), .accepted_o(accepted[1])
     ,.rejected_o(rejected[1]), .selected_o(selected[1]), .woken_o(woken[1]));

  scheduler_dataflow_checker #(.els_p(5), .src_tags_p(1), .wakeup_tags_p(3)
                              ,.tag_width_p(4), .seed_p(3)) c2
    (.clk_i(clk), .done_o(done[2]), .errors_o(errors[2]), .accepted_o(accepted[2])
     ,.rejected_o(rejected[2]), .selected_o(selected[2]), .woken_o(woken[2]));

  initial begin
    int total_errors, total_accepted;
    wait (&done);
    total_errors = 0;
    total_accepted = 0;
    for (int i = 0; i < cases_lp; i++) begin
      total_errors += errors[i];
      total_accepted += accepted[i];
    end
    if (total_errors != 0)
      $fatal(1, "[BSG_ERROR] bsg_scheduler_dataflow: %0d mismatches", total_errors);
    $display("[BSG_FINISH] bsg_scheduler_dataflow: %0d configurations, %0d operations accepted, no mismatches"
             , cases_lp, total_accepted);
    $finish;
  end

  initial begin
    #1000000;
    $fatal(1, "[BSG_ERROR] bsg_scheduler_dataflow timeout");
  end
endmodule
