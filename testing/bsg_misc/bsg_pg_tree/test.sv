// Exhaustive test of bsg_pg_tree on a 4-bit tree of black cells
// (Harris & Weste, 4th ed., p. 438): two cells in row 0 combine bits [1:0]
// and [3:2], and one cell in row 1 combines those two groups into [3:0].
//
// For every pair of 4-bit numbers a and b, with p = a | b and g = a & b,
// each group generate must be the carry out of the sum of a and b over its
// span, and each group propagate must be the AND of p over its span.

module test();

  localparam input_width_lp  = 4;
  localparam output_width_lp = 3;
  localparam nodes_lp        = 3;

  localparam int l_edge_lp    [nodes_lp-1:0] = '{0,2,6};
  localparam int r_edge_lp    [nodes_lp-1:0] = '{1,3,7};
  localparam int o_edge_lp    [nodes_lp-1:0] = '{6,7,8};
  localparam int node_type_lp [nodes_lp-1:0] = '{0,0,0};
  localparam int row_lp       [nodes_lp-1:0] = '{0,0,1};

  logic [input_width_lp-1:0]  a, b;
  wire  [output_width_lp-1:0] p_lo, g_lo;

  bsg_pg_tree #(.input_width_p  (input_width_lp)
                ,.output_width_p(output_width_lp)
                ,.nodes_p    (nodes_lp)
                ,.l_edge_p   (l_edge_lp)
                ,.r_edge_p   (r_edge_lp)
                ,.o_edge_p   (o_edge_lp)
                ,.node_type_p(node_type_lp)
                ,.row_p      (row_lp)
               ) bpc
  (.p_i (a | b)
   ,.g_i(a & b)
   ,.p_o(p_lo)   // {P[3:0], P[3:2], P[1:0]}
   ,.g_o(g_lo)   // {G[3:0], G[3:2], G[1:0]}
  );

  logic [2:0] sum_lo, sum_hi;
  logic [4:0] sum;
  logic [output_width_lp-1:0] g_expected, p_expected;
  int g_errors, p_errors;

  initial begin
    g_errors = 0;
    p_errors = 0;

    for (int i = 0; i < 256; i++) begin
      {a, b} = 8'(i);
      #1;

      sum_lo = a[1:0] + b[1:0];
      sum_hi = a[3:2] + b[3:2];
      sum    = a + b;
      g_expected = {sum[4], sum_hi[2], sum_lo[2]};
      p_expected = {&(a | b), &(a[3:2] | b[3:2]), &(a[1:0] | b[1:0])};

      if (g_lo !== g_expected) begin
        g_errors++;
        if (g_errors <= 4)
          $display("[BSG_ERROR] a=%b b=%b: g_o=%b, expected %b (p_o=%b, expected %b)"
                   , a, b, g_lo, g_expected, p_lo, p_expected);
      end

      if (p_lo !== p_expected) begin
        p_errors++;
        if (p_errors <= 4 && g_lo === g_expected)
          $display("[BSG_ERROR] a=%b b=%b: p_o=%b, expected %b"
                   , a, b, p_lo, p_expected);
      end
    end

    if (g_errors != 0 || p_errors != 0)
      $fatal(1, "[BSG_ERROR] bsg_pg_tree: of 256 input pairs, %0d give a wrong g_o and %0d a wrong p_o"
             , g_errors, p_errors);

    $display("[BSG_FINISH] bsg_pg_tree: all 256 input pairs passed");
    $finish;
  end

endmodule
