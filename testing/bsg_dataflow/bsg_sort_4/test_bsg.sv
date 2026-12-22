// Test of bsg_sort_4 and bsg_sort_stable, which are the same 4-item
// sorting network and are both described as stable.
//
// Every input word carries its original position (0..3) in bits [1:0].
// For each input, the test checks that each module's output
//   - is sorted: keys do not decrease from o[0] to o[3];
//   - is a permutation of the input: each original word appears once,
//     with all of its bits intact;
//   - is stable: items with equal keys keep their original order.
//
// Part 1 uses a 2-bit key in bits [3:2] and tries all 256 key patterns,
// which covers every way that four keys can tie or be ordered.
//
// Part 2 uses a 4-bit key in bits [7:4] of a 12-bit word, so that the
// key field sits in the middle and bits [11:8] and [3:2] are payload that
// must travel with it. It tries random inputs, half of them with keys
// drawn from {0,1} or {0..3} so that ties are common.

`include "bsg_defines.sv"

module test_bsg;

  localparam items_lp       = 4;
  localparam wide_width_lp  = 12;
  localparam random_tests_lp = 20000;

  // Part 1: 2-bit key in [3:2], original position in [1:0].
  logic [3:0] narrow_li     [items_lp-1:0];
  wire  [3:0] narrow_4_lo   [items_lp-1:0];
  wire  [3:0] narrow_s_lo   [items_lp-1:0];

  bsg_sort_4 #(.width_p(4), .t_p(3), .b_p(2)) narrow_sort_4
    (.i(narrow_li), .o(narrow_4_lo));

  bsg_sort_stable #(.width_p(4), .items_p(items_lp), .t_p(3), .b_p(2)) narrow_sort_stable
    (.i(narrow_li), .o(narrow_s_lo));

  // Part 2: 4-bit key in [7:4], payload in [11:8] and [3:2],
  // original position in [1:0].
  logic [wide_width_lp-1:0] wide_li   [items_lp-1:0];
  wire  [wide_width_lp-1:0] wide_4_lo [items_lp-1:0];
  wire  [wide_width_lp-1:0] wide_s_lo [items_lp-1:0];

  bsg_sort_4 #(.width_p(wide_width_lp), .t_p(7), .b_p(4)) wide_sort_4
    (.i(wide_li), .o(wide_4_lo));

  bsg_sort_stable #(.width_p(wide_width_lp), .items_p(items_lp), .t_p(7), .b_p(4)) wide_sort_stable
    (.i(wide_li), .o(wide_s_lo));

  typedef logic [wide_width_lp-1:0] word_t;

  // Error counts, indexed by module (0 = bsg_sort_4, 1 = bsg_sort_stable)
  // and by part (0 = all 2-bit key patterns, 1 = random wide inputs).
  int not_sorted   [2][2];
  int not_permuted [2][2];
  int not_stable   [2][2];
  int shown        [2];
  int tests        [2];
  int errors;

  // Check one output against its input. t and b give the key's bit range.
  // Returns a mask: 1 = not sorted, 2 = not a permutation, 4 = not stable.
  function automatic int check_output(input word_t in_w  [items_lp-1:0]
                                      , input word_t out_w [items_lp-1:0]
                                      , input int t
                                      , input int b);
    int result;
    logic [items_lp-1:0] seen;
    word_t mask;
    word_t key_a, key_b;

    result = 0;
    seen   = '0;
    mask   = word_t'((1 << (t - b + 1)) - 1);

    for (int j = 0; j < items_lp; j++) begin
      int pos;
      pos = int'(out_w[j][1:0]);
      if (seen[pos] || out_w[j] !== in_w[pos])
        result |= 2;
      seen[pos] = 1'b1;
    end

    for (int j = 0; j < items_lp-1; j++) begin
      key_a = (out_w[j]   >> b) & mask;
      key_b = (out_w[j+1] >> b) & mask;
      if (key_a > key_b)
        result |= 1;
      else if (key_a == key_b && out_w[j][1:0] > out_w[j+1][1:0])
        result |= 4;
    end

    return result;
  endfunction

  function automatic string module_name(input int m);
    return (m == 0) ? "bsg_sort_4" : "bsg_sort_stable";
  endfunction

  task automatic record(input int m
                        , input int part
                        , input int result
                        , input word_t in_w  [items_lp-1:0]
                        , input word_t out_w [items_lp-1:0]
                        , input int t
                        , input int b);
    word_t mask;
    string flags;
    mask  = word_t'((1 << (t - b + 1)) - 1);
    flags = "";
    if (result[0]) flags = {flags, " [not sorted]"};
    if (result[1]) flags = {flags, " [not a permutation]"};
    if (result[2]) flags = {flags, " [not stable]"};

    if (result[0]) not_sorted[m][part]++;
    if (result[1]) not_permuted[m][part]++;
    if (result[2]) not_stable[m][part]++;

    if (result != 0 && shown[m] < 4) begin
      shown[m]++;
      $display("[BSG_ERROR] %s: keys at positions 0..3 = %0d %0d %0d %0d; output (key.position) = %0d.%0d %0d.%0d %0d.%0d %0d.%0d%s"
               , module_name(m)
               , (in_w[0] >> b) & mask, (in_w[1] >> b) & mask
               , (in_w[2] >> b) & mask, (in_w[3] >> b) & mask
               , (out_w[0] >> b) & mask, out_w[0][1:0]
               , (out_w[1] >> b) & mask, out_w[1][1:0]
               , (out_w[2] >> b) & mask, out_w[2][1:0]
               , (out_w[3] >> b) & mask, out_w[3][1:0]
               , flags);
    end
  endtask

  initial begin
    word_t in_w  [items_lp-1:0];
    word_t out_w [items_lp-1:0];
    int    key_range;

    for (int m = 0; m < 2; m++) begin
      for (int part = 0; part < 2; part++) begin
        not_sorted[m][part]   = 0;
        not_permuted[m][part] = 0;
        not_stable[m][part]   = 0;
      end
      shown[m] = 0;
      tests[m] = 0;
    end

    // Part 1: every pattern of four 2-bit keys.
    for (int p = 0; p < 256; p++) begin
      for (int j = 0; j < items_lp; j++)
        narrow_li[j] = {2'((p >> (2*j)) & 3), 2'(j)};
      #1;
      tests[0]++;

      for (int j = 0; j < items_lp; j++)
        in_w[j] = word_t'(narrow_li[j]);

      for (int j = 0; j < items_lp; j++) out_w[j] = word_t'(narrow_4_lo[j]);
      record(0, 0, check_output(in_w, out_w, 3, 2), in_w, out_w, 3, 2);

      for (int j = 0; j < items_lp; j++) out_w[j] = word_t'(narrow_s_lo[j]);
      record(1, 0, check_output(in_w, out_w, 3, 2), in_w, out_w, 3, 2);
    end

    // Part 2: random keys in the middle of a wider word.
    for (int n = 0; n < random_tests_lp; n++) begin
      case ($urandom_range(3))
        0:       key_range = 2;
        1:       key_range = 4;
        default: key_range = 16;
      endcase

      for (int j = 0; j < items_lp; j++)
        wide_li[j] = { 4'($urandom)
                       , 4'($urandom_range(key_range-1))
                       , 2'($urandom)
                       , 2'(j) };
      #1;
      tests[1]++;

      for (int j = 0; j < items_lp; j++)
        in_w[j] = wide_li[j];

      for (int j = 0; j < items_lp; j++) out_w[j] = wide_4_lo[j];
      record(0, 1, check_output(in_w, out_w, 7, 4), in_w, out_w, 7, 4);

      for (int j = 0; j < items_lp; j++) out_w[j] = wide_s_lo[j];
      record(1, 1, check_output(in_w, out_w, 7, 4), in_w, out_w, 7, 4);
    end

    errors = 0;
    for (int m = 0; m < 2; m++)
      for (int part = 0; part < 2; part++) begin
        $display("%s: of %0d %s, %0d not sorted, %0d not a permutation, %0d not stable"
                 , module_name(m), tests[part]
                 , (part == 0) ? "2-bit key patterns" : "random wide inputs"
                 , not_sorted[m][part], not_permuted[m][part], not_stable[m][part]);
        errors += not_sorted[m][part] + not_permuted[m][part] + not_stable[m][part];
      end

    if (errors != 0)
      $fatal(1, "[BSG_ERROR] bsg_sort_4: %0d failed checks (counts above)", errors);

    $display("[BSG_FINISH] bsg_sort_4 and bsg_sort_stable: all %0d 2-bit key patterns and %0d random wide inputs sorted stably"
             , tests[0], tests[1]);
    $finish;
  end

endmodule
