// Test of bsg_mux_butterfly for els_p = 1, 2, 4 and 8.
//
// The header's table gives data_o[k] = data_i[k ^ sel_i]. With els_p = 1
// there is nothing to swap, so data_o must equal data_i for either value of
// the (1-bit) sel_i, as bsg_mux does for els_p = 1.
//
// Each configuration tries every sel_i with all-ones words, with distinct
// words, and with 200 sets of random words. The comparison uses !==, so an
// undriven (z) or unknown (x) output bit fails in a 4-state simulator, and
// the all-ones words make an undriven bit that reads as 0 fail in Verilator.

`include "bsg_defines.sv"

module check_butterfly #(parameter width_p = 3, parameter els_p = 4);

  localparam lg_els_lp = `BSG_SAFE_CLOG2(els_p);

  logic [els_p-1:0][width_p-1:0] data_li, expected;
  logic [lg_els_lp-1:0] sel_li;
  wire  [els_p-1:0][width_p-1:0] data_lo;

  bsg_mux_butterfly #(.width_p(width_p), .els_p(els_p)) dut
    (.data_i (data_li)
     ,.sel_i (sel_li)
     ,.data_o(data_lo)
    );

  int checks = 0, errors = 0;
  int unsigned rng = 32'h1234_5678 + els_p;

  function automatic int unsigned xorshift32();
    rng ^= rng << 13;
    rng ^= rng >> 17;
    rng ^= rng << 5;
    return rng;
  endfunction

  task automatic run();
    for (int t = 0; t < 202; t++) begin
      for (int k = 0; k < els_p; k++)
        case (t)
          0:       data_li[k] = '1;
          1:       data_li[k] = width_p'(k + 1);
          default: data_li[k] = width_p'(xorshift32());
        endcase

      for (int s = 0; s < (1 << lg_els_lp); s++) begin
        sel_li = lg_els_lp'(s);
        for (int k = 0; k < els_p; k++)
          expected[k] = (els_p == 1) ? data_li[k] : data_li[k ^ s];
        #1;
        checks++;
        if (data_lo !== expected) begin
          errors++;
          if (errors <= 4)
            $display("[BSG_ERROR] els_p=%0d sel_i=%b data_i=%b: data_o=%b, expected %b"
                     , els_p, sel_li, data_li, data_lo, expected);
        end
      end
    end
    $display("els_p=%0d width_p=%0d: %0d of %0d checks failed", els_p, width_p, errors, checks);
  endtask

endmodule

module test();

  check_butterfly #(.width_p(2), .els_p(1)) e1();
  check_butterfly #(.width_p(3), .els_p(2)) e2();
  check_butterfly #(.width_p(3), .els_p(4)) e4();
  check_butterfly #(.width_p(2), .els_p(8)) e8();

  initial begin
    int errors;
    e1.run();
    e2.run();
    e4.run();
    e8.run();
    errors = e1.errors + e2.errors + e4.errors + e8.errors;
    if (errors != 0)
      $fatal(1, "[BSG_ERROR] bsg_mux_butterfly: %0d checks failed", errors);
    $display("[BSG_FINISH] bsg_mux_butterfly: all checks passed for els_p = 1, 2, 4 and 8");
    $finish;
  end

endmodule
