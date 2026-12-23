`include "bsg_defines.sv"
`include "bsg_cache.svh"

// The tv stage of bsg_cache checks two assertions on the tag RAM read of each
// request: at most one way hits, and at least one way of the set is unlocked.
// TAGST and the uncached operations do not read the tag RAM, so for them the
// tag RAM output (latch_last_read_p=1) still holds the last read, or its
// power-up value if nothing has been read yet. That happens during the TAGST
// sweep after reset. The tag RAM is not reset, so a two-state or random-init
// simulator, or a formal tool, may start it with every way valid, locked and
// tag 0. This test sets that power-up value, then runs the normal TAGST
// sweep and a few ordinary requests. No assertion may fire.
module test_bsg;
  `include "bsg_nonsynth_cache_directed_test.svh"

  // Every way {valid=1, lock=1, tag=0}: two valid ways with the same tag and
  // all ways locked, as the power-up value of the tag RAM's output register.
  localparam tag_info_width_lp = 2 + addr_width_lp - way_offset_lp;
  initial begin
    #1 dut.tag_mem.synth.nz.llr.dff_bypass.dff.data_r
         = {ways_lp{2'b11, (tag_info_width_lp-2)'(0)}};
  end

  initial begin
    clear_tags();
    add(SW,          10'h000, 32'h01234567);
    add(LW,          10'h000, '0, '0, 1, 32'h01234567, "cached load after the sweep");
    add(TAGST,       tagst_addr(3, 1));
    add(LW,          10'h000, '0, '0, 1, 32'h01234567, "cached load after a TAGST");

    run_requests();
    finish_test();
  end
endmodule
