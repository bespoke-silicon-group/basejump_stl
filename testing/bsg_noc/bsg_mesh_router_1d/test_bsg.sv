// Directed test of a 1-D bsg_mesh_router (dims_p=1: ports P=0, W=1, E=2).
//
// The router sits at x=5. Each case offers one flit on one input and checks
// that it leaves on the expected output, in the same cycle, and is accepted.
// The three cases addressed to x=5 must leave on port P.

`include "bsg_defines.sv"

module test_bsg;

  localparam width_lp   = 32;
  localparam x_width_lp = 4;
  localparam y_width_lp = 4;
  localparam my_x_lp    = 5;

  logic clk = 1'b0;
  logic reset = 1'b1;

  logic [2:0][width_lp-1:0] data_li;
  logic [2:0]               v_li, ready_and_li;
  logic [2:0]               yumi_lo, v_lo;
  logic [2:0][width_lp-1:0] data_lo;

  // dims_p=1 has no default routing matrix. Indexed [out][in], inputs {E,W,P}:
  // E <- {W,P}, W <- {E,P}, P <- {E,W,P}.
  bsg_mesh_router #(
    .width_p(width_lp)
    ,.x_cord_width_p(x_width_lp)
    ,.y_cord_width_p(y_width_lp)
    ,.dims_p(1)
    ,.routing_matrix_p({3'b011, 3'b101, 3'b111})
  ) dut (
    .clk_i(clk)
    ,.reset_i(reset)
    ,.data_i(data_li)
    ,.v_i(v_li)
    ,.yumi_o(yumi_lo)
    ,.ready_and_i(ready_and_li)
    ,.data_o(data_lo)
    ,.v_o(v_lo)
    ,.my_x_i(x_width_lp'(my_x_lp))
    ,.my_y_i(y_width_lp'(0))
  );

  int errors = 0;

  // Offer one flit for x on input in; expect it on output exp_out.
  task automatic check(int in, int x, int exp_out);
    v_li = '0;
    data_li = '0;
    ready_and_li = '1;
    v_li[in] = 1'b1;
    data_li[in] = {24'hABCDE0 + 24'(in), y_width_lp'(0), x_width_lp'(x)};
    #1;
    if (v_lo !== 3'(1 << exp_out) || data_lo[exp_out] !== data_li[in]) begin
      errors++;
      $display("FAIL: input %0d, x=%0d: v_o=%b, expected the flit on output %0d", in, x, v_lo, exp_out);
    end
    if (yumi_lo[in] !== 1'b1) begin
      errors++;
      $display("FAIL: input %0d, x=%0d: yumi_o=%b, expected the flit to be accepted", in, x, yumi_lo);
    end
    #1 clk = 1'b1;
    #1 clk = 1'b0;
  endtask

  initial begin
    v_li = '0;
    data_li = '0;
    ready_and_li = '1;
    #1 clk = 1'b1;
    #1 clk = 1'b0;
    reset = 1'b0;

    check(0, my_x_lp, 0); // from P, to this node: P
    check(0, 3,       1); // from P, to the west: W
    check(0, 9,       2); // from P, to the east: E
    check(1, my_x_lp, 0); // from W, arrived: P
    check(1, 9,       2); // from W, passing east: E
    check(2, my_x_lp, 0); // from E, arrived: P
    check(2, 2,       1); // from E, passing west: W

    if (errors != 0)
      $fatal(1, "bsg_mesh_router_1d: %0d errors", errors);
    $display("[BSG_FINISH] bsg_mesh_router_1d: all 7 cases passed");
    $finish;
  end

endmodule
