// Test of bsg_fpu_classify against the RISC-V FCLASS encoding in its header.
//
// Formats of 16 bits or fewer are checked for every input; binary32 is
// checked for its special values and for random inputs. The 8- and 10-bit
// formats (FP8 E4M3, E5M2 and E3M4, and e_p=5, m_p=4) are narrower than the
// 10 class bits, so class_o must still be 10 bits wide there.

module check_classify #(parameter e_p = 8, parameter m_p = 23);

  localparam width_lp     = e_p + m_p + 1;
  localparam out_width_lp = (width_lp > 10) ? width_lp : 10;
  localparam exhaustive_lp = (width_lp <= 16);

  logic [width_lp-1:0]     a;
  wire  [out_width_lp-1:0] class_o;
  logic [out_width_lp-1:0] expected;

  bsg_fpu_classify #(.e_p(e_p), .m_p(m_p)) dut (.a_i(a), .class_o(class_o));

  int checks = 0, errors = 0;

  // expected class, from the header: 0 -inf, 1 -normal, 2 -subnormal, 3 -0,
  // 4 +0, 5 +subnormal, 6 +normal, 7 +inf, 8 signaling NaN, 9 quiet NaN.
  function automatic logic [out_width_lp-1:0] fclass(logic [width_lp-1:0] x);
    logic           sign = x[width_lp-1];
    logic [e_p-1:0] exp  = x[m_p+:e_p];
    logic [m_p-1:0] man  = x[0+:m_p];
    int bit_idx;
    if (exp == '1)
      bit_idx = (man == '0) ? (sign ? 0 : 7) : (man[m_p-1] ? 9 : 8);
    else if (exp == '0)
      bit_idx = (man == '0) ? (sign ? 3 : 4) : (sign ? 2 : 5);
    else
      bit_idx = sign ? 1 : 6;
    return out_width_lp'(1) << bit_idx;
  endfunction

  task automatic check(logic [width_lp-1:0] x);
    a = x;
    expected = fclass(x);
    #1;
    checks++;
    if (class_o !== expected) begin
      errors++;
      if (errors <= 4)
        $display("[BSG_ERROR] e_p=%0d m_p=%0d a=%h: class_o=%b, expected %b"
                 , e_p, m_p, x, class_o, expected);
    end
  endtask

  task automatic run();
    if (exhaustive_lp) begin
      for (int k = 0; k < (1 << width_lp); k++)
        check(width_lp'(k));
    end
    else begin
      for (int s = 0; s < 2; s++) begin
        check({s[0], {e_p{1'b1}}, {m_p{1'b0}}});           // infinity
        check({s[0], {e_p{1'b1}}, 1'b1, {(m_p-1){1'b0}}}); // quiet NaN
        check({s[0], {e_p{1'b1}}, {m_p{1'b1}}});           // quiet NaN
        check({s[0], {e_p{1'b1}}, {(m_p-1){1'b0}}, 1'b1}); // signaling NaN
        check({s[0], {e_p{1'b1}}, 1'b0, {(m_p-1){1'b1}}}); // signaling NaN
        check({s[0], {e_p{1'b0}}, {m_p{1'b0}}});           // zero
        check({s[0], {e_p{1'b0}}, {(m_p-1){1'b0}}, 1'b1}); // subnormal
        check({s[0], {e_p{1'b0}}, {m_p{1'b1}}});           // subnormal
        check({s[0], {(e_p-1){1'b0}}, 1'b1, {m_p{1'b0}}}); // smallest normal
        check({s[0], {(e_p-1){1'b1}}, 1'b0, {m_p{1'b1}}}); // largest normal
      end
      for (int k = 0; k < 100000; k++)
        check(width_lp'({$urandom, $urandom}));
    end
    $display("e_p=%0d m_p=%0d: %0d of %0d inputs failed", e_p, m_p, errors, checks);
  endtask

endmodule

module test();

  check_classify #(.e_p(4),  .m_p(3))  e4m3();   // FP8 E4M3
  check_classify #(.e_p(5),  .m_p(2))  e5m2();   // FP8 E5M2
  check_classify #(.e_p(3),  .m_p(4))  e3m4();   // FP8 E3M4
  check_classify #(.e_p(5),  .m_p(4))  e5m4();   // 10 bits
  check_classify #(.e_p(5),  .m_p(10)) e5m10();  // binary16
  check_classify #(.e_p(8),  .m_p(7))  e8m7();   // bfloat16
  check_classify #(.e_p(8),  .m_p(23)) e8m23();  // binary32

  initial begin
    int errors;
    e4m3.run();
    e5m2.run();
    e3m4.run();
    e5m4.run();
    e5m10.run();
    e8m7.run();
    e8m23.run();
    errors = e4m3.errors + e5m2.errors + e3m4.errors + e5m4.errors
           + e5m10.errors + e8m7.errors + e8m23.errors;
    if (errors != 0)
      $fatal(1, "[BSG_ERROR] bsg_fpu_classify: %0d inputs failed", errors);
    $display("[BSG_FINISH] bsg_fpu_classify: all inputs passed");
    $finish;
  end

endmodule
