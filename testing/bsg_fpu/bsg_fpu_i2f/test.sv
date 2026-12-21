// Test of bsg_fpu_i2f: the result must be the integer rounded to nearest,
// ties to even, and infinity when the rounded value is too large for the
// format.
//
// The integer is e_p+m_p+1 bits wide, like the float. In formats with a
// narrow exponent, such as FP8 E3M4, the largest integers are beyond the
// largest float, so the conversion overflows. Every input is checked, both
// signed and unsigned, for formats of up to 16 bits; binary32 is checked for
// the integers next to each power of two and for random inputs.

module check_i2f #(parameter e_p = 8, parameter m_p = 23);

  localparam width_lp = e_p + m_p + 1;
  localparam bias_lp  = (1 << (e_p-1)) - 1;
  localparam emax_lp  = (1 << e_p) - 1;    // the exponent of infinity
  localparam exhaustive_lp = (width_lp <= 16);

  logic clk = 1'b0, reset = 1'b1;
  logic v_li = 1'b0, signed_li = 1'b0;
  logic [width_lp-1:0] a_li = '0;
  logic ready_and_lo, v_lo;
  logic [width_lp-1:0] z_lo;

  bsg_fpu_i2f #(.e_p(e_p), .m_p(m_p)) dut (
    .clk_i(clk)
    ,.reset_i(reset)
    ,.en_i(1'b1)
    ,.v_i(v_li)
    ,.signed_i(signed_li)
    ,.a_i(a_li)
    ,.ready_and_o(ready_and_lo)
    ,.v_o(v_lo)
    ,.z_o(z_lo)
    ,.yumi_i(v_lo)
  );

  int checks = 0, errors = 0;

  // the expected result, by integer arithmetic
  function automatic logic [width_lp-1:0] expected_f(logic [width_lp-1:0] a, logic sgn);
    logic                neg = sgn & a[width_lp-1];
    logic [width_lp-1:0] neg_a = width_lp'(~a + 1'b1);  // -(-2^(width_lp-1)) is 2^(width_lp-1)
    logic [63:0]         mag = 64'(neg ? neg_a : a);
    int                  msb = 0;
    logic [63:0]         q, rem, half;
    int                  e;
    if (mag == 0) return '0;
    for (int k = 0; k < 64; k++) if (mag[k]) msb = k;
    if (msb <= m_p) begin
      q = mag << (m_p - msb);
    end
    else begin
      q    = mag >> (msb - m_p);
      rem  = mag & ((64'(1) << (msb - m_p)) - 1);
      half = 64'(1) << (msb - m_p - 1);
      if (rem > half || (rem == half && q[0])) q = q + 1;
    end
    e = msb;
    if (q == (64'(1) << (m_p+1))) begin
      q = q >> 1;
      e = e + 1;
    end
    if (e + bias_lp >= emax_lp)
      return {neg, {e_p{1'b1}}, {m_p{1'b0}}};
    return {neg, e_p'(e + bias_lp), q[m_p-1:0]};
  endfunction

  task automatic tick();
    #1 clk = 1'b1;
    #1 clk = 1'b0;
  endtask

  // send one integer; the result appears on the next cycle
  task automatic check(logic [width_lp-1:0] a, logic sgn);
    logic [width_lp-1:0] exp_z;
    a_li = a;
    signed_li = sgn;
    v_li = 1'b1;
    exp_z = expected_f(a, sgn);
    tick();
    v_li = 1'b0;
    #0.5;
    checks++;
    if (!v_lo || z_lo !== exp_z) begin
      errors++;
      if (errors <= 4)
        $display("[BSG_ERROR] e_p=%0d m_p=%0d signed_i=%0d a_i=%h: v_o=%b z_o=%h, expected %h"
                 , e_p, m_p, sgn, a, v_lo, z_lo, exp_z);
    end
    tick();
  endtask

  task automatic run();
    reset = 1'b1;
    tick();
    tick();
    reset = 1'b0;
    for (int s = 0; s < 2; s++) begin
      if (exhaustive_lp) begin
        for (int k = 0; k < (1 << width_lp); k++)
          check(width_lp'(k), s[0]);
      end
      else begin
        for (int p = 0; p < width_lp; p++)
          for (int d = -2; d <= 2; d++)
            check(width_lp'((64'(1) << p) + d), s[0]);
        for (int k = 0; k < 20000; k++)
          check(width_lp'({$urandom, $urandom}), s[0]);
      end
    end
    $display("e_p=%0d m_p=%0d: %0d of %0d conversions failed", e_p, m_p, errors, checks);
  endtask

endmodule

module test();

  check_i2f #(.e_p(4),  .m_p(3))  e4m3();   // FP8 E4M3
  check_i2f #(.e_p(5),  .m_p(2))  e5m2();   // FP8 E5M2
  check_i2f #(.e_p(3),  .m_p(4))  e3m4();   // FP8 E3M4
  check_i2f #(.e_p(3),  .m_p(2))  e3m2();   // FP6 E3M2
  check_i2f #(.e_p(4),  .m_p(5))  e4m5();   // 10 bits
  check_i2f #(.e_p(5),  .m_p(10)) e5m10();  // binary16
  check_i2f #(.e_p(8),  .m_p(7))  e8m7();   // bfloat16
  check_i2f #(.e_p(8),  .m_p(23)) e8m23();  // binary32

  initial begin
    int errors;
    e4m3.run();
    e5m2.run();
    e3m4.run();
    e3m2.run();
    e4m5.run();
    e5m10.run();
    e8m7.run();
    e8m23.run();
    errors = e4m3.errors + e5m2.errors + e3m4.errors + e3m2.errors
           + e4m5.errors + e5m10.errors + e8m7.errors + e8m23.errors;
    if (errors != 0)
      $fatal(1, "[BSG_ERROR] bsg_fpu_i2f: %0d conversions failed", errors);
    $display("[BSG_FINISH] bsg_fpu_i2f: all conversions passed");
    $finish;
  end

endmodule
