// Test of bsg_fpu_f2i against the rules in its header and the README: the
// fractional part is dropped (round toward zero); invalid_o is raised for
// NaN, infinity, and a truncated value that does not fit the integer; with
// invalid_o, the output is the largest integer for a value that is too big,
// +infinity or NaN, and the smallest (0 for unsigned) for one that is too
// negative or -infinity.
//
// The integer is e_p+m_p+1 bits wide. Every input is checked, signed and
// unsigned, for formats of up to 16 bits, including formats with a narrow
// exponent (e_p=3), where the shift amount needs more bits than e_p.
// binary32 is checked at the exponents around the integer range, at the
// special values, and for random inputs.

module check_f2i #(parameter e_p = 8, parameter m_p = 23);

  localparam width_lp = e_p + m_p + 1;
  localparam bias_lp  = (1 << (e_p-1)) - 1;
  localparam exhaustive_lp = (width_lp <= 16);

  logic [width_lp-1:0] a;
  logic                signed_li;
  wire  [width_lp-1:0] z;
  wire                 invalid;

  bsg_fpu_f2i #(.e_p(e_p), .m_p(m_p)) dut (
    .a_i(a)
    ,.signed_i(signed_li)
    ,.z_o(z)
    ,.invalid_o(invalid)
  );

  int checks = 0, errors = 0;

  // the expected {z_o, invalid_o}, by integer arithmetic
  function automatic logic [width_lp:0] expected_f(logic [width_lp-1:0] x, logic sgn);
    logic           s   = x[width_lp-1];
    logic [e_p-1:0] exp = x[m_p+:e_p];
    logic [m_p-1:0] man = x[0+:m_p];
    logic [width_lp-1:0] int_max = sgn ? {1'b0, {(width_lp-1){1'b1}}} : '1;
    logic [width_lp-1:0] int_min = sgn ? {1'b1, {(width_lp-1){1'b0}}} : '0;
    logic [255:0]   mag;
    int             e = int'(exp) - bias_lp;   // unbiased exponent
    if (exp == '1)                             // NaN or infinity
      return (man != '0 || !s) ? {int_max, 1'b1} : {int_min, 1'b1};
    if (exp == '0 || e < 0)                    // zero, denormal, or below one
      return {{width_lp{1'b0}}, 1'b0};
    if (e >= width_lp)                         // at least 2^width_lp
      return s ? {int_min, 1'b1} : {int_max, 1'b1};
    mag = ({1'b1, man} << e) >> m_p;           // truncated magnitude
    if (!s) begin
      if (mag > 256'(int_max)) return {int_max, 1'b1};
      return {width_lp'(mag), 1'b0};
    end
    if (!sgn)                                  // negative, at least one, to unsigned
      return {int_min, 1'b1};
    if (mag > (256'(1) << (width_lp-1))) return {int_min, 1'b1};
    return {width_lp'(~mag + 1'b1), 1'b0};
  endfunction

  task automatic check(logic [width_lp-1:0] x, logic sgn);
    logic [width_lp:0] exp_zi;
    a = x;
    signed_li = sgn;
    exp_zi = expected_f(x, sgn);
    #1;
    checks++;
    if ({z, invalid} !== exp_zi) begin
      errors++;
      if (errors <= 4)
        $display("[BSG_ERROR] e_p=%0d m_p=%0d signed_i=%0d a_i=%h: z_o=%h invalid_o=%b, expected %h %b"
                 , e_p, m_p, sgn, x, z, invalid, exp_zi[width_lp:1], exp_zi[0]);
    end
  endtask

  task automatic run();
    for (int sg = 0; sg < 2; sg++) begin
      if (exhaustive_lp) begin
        for (int k = 0; k < (1 << width_lp); k++)
          check(width_lp'(k), sg[0]);
      end
      else begin
        for (int s = 0; s < 2; s++)
          for (int e = bias_lp - 2; e <= bias_lp + width_lp + 1; e++) begin
            check({s[0], e_p'(e), {m_p{1'b0}}}, sg[0]);
            check({s[0], e_p'(e), {m_p{1'b1}}}, sg[0]);
            check({s[0], e_p'(e), 1'b1, {(m_p-1){1'b0}}}, sg[0]);
            check({s[0], e_p'(e), m_p'($urandom)}, sg[0]);
          end
        for (int s = 0; s < 2; s++) begin
          check({s[0], {e_p{1'b1}}, {m_p{1'b0}}}, sg[0]);  // infinity
          check({s[0], {e_p{1'b1}}, {m_p{1'b1}}}, sg[0]);  // NaN
          check({s[0], {e_p{1'b0}}, {m_p{1'b0}}}, sg[0]);  // zero
          check({s[0], {e_p{1'b0}}, {m_p{1'b1}}}, sg[0]);  // denormal
        end
        for (int k = 0; k < 20000; k++)
          check(width_lp'({$urandom, $urandom}), sg[0]);
      end
    end
    $display("e_p=%0d m_p=%0d: %0d of %0d conversions failed", e_p, m_p, errors, checks);
  endtask

endmodule

module test();

  check_f2i #(.e_p(4),  .m_p(3))  e4m3();   // FP8 E4M3
  check_f2i #(.e_p(5),  .m_p(2))  e5m2();   // FP8 E5M2
  check_f2i #(.e_p(3),  .m_p(4))  e3m4();   // FP8 E3M4
  check_f2i #(.e_p(3),  .m_p(5))  e3m5();   // 9 bits
  check_f2i #(.e_p(3),  .m_p(6))  e3m6();   // 10 bits
  check_f2i #(.e_p(5),  .m_p(10)) e5m10();  // binary16
  check_f2i #(.e_p(8),  .m_p(7))  e8m7();   // bfloat16
  check_f2i #(.e_p(8),  .m_p(23)) e8m23();  // binary32

  initial begin
    int errors;
    e4m3.run();
    e5m2.run();
    e3m4.run();
    e3m5.run();
    e3m6.run();
    e5m10.run();
    e8m7.run();
    e8m23.run();
    errors = e4m3.errors + e5m2.errors + e3m4.errors + e3m5.errors
           + e3m6.errors + e5m10.errors + e8m7.errors + e8m23.errors;
    if (errors != 0)
      $fatal(1, "[BSG_ERROR] bsg_fpu_f2i: %0d conversions failed", errors);
    $display("[BSG_FINISH] bsg_fpu_f2i: all conversions passed");
    $finish;
  end

endmodule
