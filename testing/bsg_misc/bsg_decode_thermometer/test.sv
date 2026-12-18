// Exhaustive test of bsg_decode_thermometer for in_width_p = 1 to 5.
//
// For each input i, the low i bits of o must be 1 and the rest 0, that is
// o == 2**i - 1, with out_width_lp at its default of 2**in_width_p.

module check_thermometer #(parameter in_width_p = 3);

  localparam out_width_lp = 1 << in_width_p;

  logic [in_width_p-1:0]   i;
  wire  [out_width_lp-1:0] o;
  logic [out_width_lp-1:0] expected;

  bsg_decode_thermometer #(.in_width_p(in_width_p)) dut (.i(i), .o(o));

  int checks = 0, errors = 0;

  task automatic run();
    for (int k = 0; k < (1 << in_width_p); k++) begin
      i = in_width_p'(k);
      expected = (out_width_lp'(1) << k) - 1'b1;
      #1;
      checks++;
      if (o !== expected) begin
        errors++;
        if (errors <= 4)
          $display("[BSG_ERROR] in_width_p=%0d i=%0d: o=%b, expected %b"
                   , in_width_p, i, o, expected);
      end
    end
    $display("in_width_p=%0d: %0d of %0d inputs failed", in_width_p, errors, checks);
  endtask

endmodule

module test();

  check_thermometer #(.in_width_p(1)) w1();
  check_thermometer #(.in_width_p(2)) w2();
  check_thermometer #(.in_width_p(3)) w3();
  check_thermometer #(.in_width_p(4)) w4();
  check_thermometer #(.in_width_p(5)) w5();

  initial begin
    int errors;
    w1.run();
    w2.run();
    w3.run();
    w4.run();
    w5.run();
    errors = w1.errors + w2.errors + w3.errors + w4.errors + w5.errors;
    if (errors != 0)
      $fatal(1, "[BSG_ERROR] bsg_decode_thermometer: %0d inputs failed", errors);
    $display("[BSG_FINISH] bsg_decode_thermometer: all inputs passed for in_width_p = 1 to 5");
    $finish;
  end

endmodule
