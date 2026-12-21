// Test of bsg_fpu_add_sub against the rules in the README: round to nearest
// even; a signaling NaN input gives a quiet NaN and invalid; a quiet NaN input
// gives a quiet NaN; inf - inf gives a quiet NaN and invalid; a denormal input
// gives a quiet NaN and unimplemented; a result too small to be normal gives
// zero and underflow; a result too large gives infinity and overflow. An
// infinite input wins over a denormal one.
//
// The reference adds exactly, in integers scaled by the smallest normal ulp,
// and then rounds. Every pair of inputs, add and subtract, is checked for
// formats of up to 9 bits, including formats with a narrow exponent (e_p=3),
// where the sticky shift amount needs more bits than e_p. Wider formats get
// random inputs. The pipeline is fed one operation per cycle and drained
// every cycle.

module check_add_sub #(parameter e_p = 5, parameter m_p = 10, parameter random_p = 0)
  (input clk_i);

  localparam width_lp = e_p + m_p + 1;
  localparam emax_lp  = (1 << e_p) - 1;
  localparam exhaustive_lp = (random_p == 0);

  // {z_o, unimplemented_o, invalid_o, overflow_o, underflow_o}
  typedef logic [width_lp+3:0] result_t;

  logic                reset = 1'b1;
  logic                v_li = 1'b0;
  logic [width_lp-1:0] a_li = '0, b_li = '0;
  logic                sub_li = 1'b0;
  wire                 ready_lo, v_lo;
  wire  [width_lp-1:0] z_lo;
  wire                 unimplemented_lo, invalid_lo, overflow_lo, underflow_lo;

  bsg_fpu_add_sub #(.e_p(e_p), .m_p(m_p)) dut (
    .clk_i(clk_i)
    ,.reset_i(reset)
    ,.en_i(1'b1)
    ,.v_i(v_li)
    ,.a_i(a_li)
    ,.b_i(b_li)
    ,.sub_i(sub_li)
    ,.ready_and_o(ready_lo)
    ,.v_o(v_lo)
    ,.z_o(z_lo)
    ,.unimplemented_o(unimplemented_lo)
    ,.invalid_o(invalid_lo)
    ,.overflow_o(overflow_lo)
    ,.underflow_o(underflow_lo)
    ,.yumi_i(v_lo)
  );

  function automatic logic [width_lp-1:0] qnan();
    return {1'b0, {e_p{1'b1}}, 1'b1, {(m_p-1){1'b0}}};
  endfunction

  function automatic logic [width_lp-1:0] inf(logic s);
    return {s, {e_p{1'b1}}, {m_p{1'b0}}};
  endfunction

  function automatic logic [width_lp-1:0] zero(logic s);
    return {s, {(e_p+m_p){1'b0}}};
  endfunction

  // magnitude of a normal or zero input, in units of 2^(1-bias-m_p)
  function automatic logic [127:0] mag(logic [width_lp-1:0] x);
    logic [e_p-1:0] e = x[m_p+:e_p];
    if (e == '0) return '0;
    return 128'({1'b1, x[0+:m_p]}) << (e - 1);
  endfunction

  function automatic result_t expected_f(logic [width_lp-1:0] a, logic [width_lp-1:0] b, logic sub);
    logic sa = a[width_lp-1];
    logic sb = b[width_lp-1] ^ sub;
    logic [e_p-1:0] ea = a[m_p+:e_p], eb = b[m_p+:e_p];
    logic [m_p-1:0] ma = a[0+:m_p], mb = b[0+:m_p];
    logic a_nan  = (ea == '1) && (ma != '0), b_nan  = (eb == '1) && (mb != '0);
    logic a_snan = a_nan && !ma[m_p-1],      b_snan = b_nan && !mb[m_p-1];
    logic a_inf  = (ea == '1) && (ma == '0), b_inf  = (eb == '1) && (mb == '0);
    logic a_zero = (ea == '0) && (ma == '0), b_zero = (eb == '0) && (mb == '0);
    logic a_den  = (ea == '0) && (ma != '0), b_den  = (eb == '0) && (mb != '0);
    logic signed [129:0] sum;
    logic [127:0] r, n, rem, half;
    logic s;
    int p, biased, sh;

    if (a_snan || b_snan) return {qnan(), 4'b0100};
    if (a_nan || b_nan)   return {qnan(), 4'b0000};
    if (a_inf && b_inf)   return (sa != sb) ? {qnan(), 4'b0100} : {inf(sa), 4'b0000};
    if (a_inf)            return {inf(sa), 4'b0000};
    if (b_inf)            return {inf(sb), 4'b0000};
    if (a_den || b_den)   return {qnan(), 4'b1000};

    sum = (sa ? -$signed({2'b0, mag(a)}) : $signed({2'b0, mag(a)}))
        + (sb ? -$signed({2'b0, mag(b)}) : $signed({2'b0, mag(b)}));
    if (sum == 0)
      return {zero(a_zero && b_zero && sa && sb), 4'b0000};
    s = (sum < 0);
    r = s ? 128'(-sum) : 128'(sum);

    p = 127;
    while (!r[p]) p--;
    biased = p + 1 - m_p;
    if (p > m_p) begin
      sh   = p - m_p;
      n    = r >> sh;
      rem  = r & ((128'(1) << sh) - 1);
      half = 128'(1) << (sh - 1);
      if (rem > half || (rem == half && n[0])) n++;
      if (n == (128'(1) << (m_p + 1))) begin
        n >>= 1;
        biased++;
      end
    end
    else
      n = r << (m_p - p);

    if (biased >= emax_lp) return {inf(s), 4'b0010};
    if (biased < 1)        return {zero(s), 4'b0001};
    return {s, e_p'(biased), n[0+:m_p], 4'b0000};
  endfunction

  result_t expected_q [$];
  logic [2*width_lp:0] input_q [$];
  result_t exp_r;
  logic [2*width_lp:0] in_r;
  int checks = 0, errors = 0;

  always @(posedge clk_i) begin
    if (!reset) begin
      if (v_lo) begin
        if (expected_q.size() == 0) begin
          errors++;
          $display("[BSG_ERROR] e_p=%0d m_p=%0d: output with no input", e_p, m_p);
        end
        else begin
          exp_r = expected_q.pop_front();
          in_r = input_q.pop_front();
          checks++;
          if ({z_lo, unimplemented_lo, invalid_lo, overflow_lo, underflow_lo} !== exp_r) begin
            errors++;
            if (errors <= 4)
              $display("[BSG_ERROR] e_p=%0d m_p=%0d: %h %s %h gave z_o=%h flags=%b, expected %h %b"
                       , e_p, m_p, in_r[2*width_lp:width_lp+1], in_r[0] ? "-" : "+", in_r[width_lp:1]
                       , z_lo, {unimplemented_lo, invalid_lo, overflow_lo, underflow_lo}
                       , exp_r[4+:width_lp], exp_r[3:0]);
          end
        end
      end
      if (v_li && ready_lo) begin
        expected_q.push_back(expected_f(a_li, b_li, sub_li));
        input_q.push_back({a_li, b_li, sub_li});
      end
    end
  end

  task automatic drive(logic [width_lp-1:0] a, logic [width_lp-1:0] b, logic sub);
    @(negedge clk_i);
    a_li = a;
    b_li = b;
    sub_li = sub;
    v_li = 1'b1;
  endtask

  task automatic run();
    repeat (3) @(negedge clk_i);
    reset = 1'b0;
    if (exhaustive_lp) begin
      for (int k = 0; k < (1 << (2*width_lp+1)); k++)
        drive(width_lp'(k >> (width_lp+1)), width_lp'(k >> 1), k[0]);
    end
    else begin
      for (int k = 0; k < random_p; k++)
        drive(width_lp'({$urandom, $urandom}), width_lp'({$urandom, $urandom}), 1'($urandom));
    end
    @(negedge clk_i);
    v_li = 1'b0;
    repeat (5) @(negedge clk_i);
    if (expected_q.size() != 0) begin
      errors++;
      $display("[BSG_ERROR] e_p=%0d m_p=%0d: %0d inputs gave no output", e_p, m_p, expected_q.size());
    end
    $display("e_p=%0d m_p=%0d: %0d of %0d results wrong", e_p, m_p, errors, checks);
    reset = 1'b1;
  endtask

endmodule

module test();

  logic clk = 1'b0;
  always #5 clk = ~clk;

  check_add_sub #(.e_p(4), .m_p(3))                     e4m3(clk);   // FP8 E4M3
  check_add_sub #(.e_p(5), .m_p(2))                     e5m2(clk);   // FP8 E5M2
  check_add_sub #(.e_p(3), .m_p(4))                     e3m4(clk);   // FP8 E3M4
  check_add_sub #(.e_p(3), .m_p(5))                     e3m5(clk);   // 9 bits
  check_add_sub #(.e_p(3), .m_p(6),  .random_p(100000)) e3m6(clk);   // 10 bits
  check_add_sub #(.e_p(4), .m_p(13), .random_p(100000)) e4m13(clk);  // 18 bits
  check_add_sub #(.e_p(5), .m_p(10), .random_p(100000)) e5m10(clk);  // binary16

  initial begin
    int errors;
    e4m3.run();
    e5m2.run();
    e3m4.run();
    e3m5.run();
    e3m6.run();
    e4m13.run();
    e5m10.run();
    errors = e4m3.errors + e5m2.errors + e3m4.errors + e3m5.errors
           + e3m6.errors + e4m13.errors + e5m10.errors;
    if (errors != 0)
      $fatal(1, "[BSG_ERROR] bsg_fpu_add_sub: %0d results wrong", errors);
    $display("[BSG_FINISH] bsg_fpu_add_sub: all results correct");
    $finish;
  end

endmodule
