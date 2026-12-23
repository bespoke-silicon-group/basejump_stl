// Test of one-entry memories (els_p = 1): the address port is one bit wide,
// and the address assertions of bsg_mem_1r1w, bsg_mem_1r1w_sync,
// bsg_mem_1rw_sync and bsg_mem_1rw_sync_mask_write_bit waive the range check
// when els_p <= 1. So the address value must not matter: a word written at
// either address value must be read back at either address value. The
// byte- and variable-masked memories, built from bsg_mem_1rw_sync, are
// checked too.

module test;

  logic clk = 1'b0, reset = 1'b1;
  int checks = 0, errors = 0;

  task automatic tick(); #5 clk = 1'b1; #5 clk = 1'b0; endtask

  task automatic check(string name, logic [7:0] got, logic [7:0] exp, logic wa, logic ra);
    checks++;
    if (got !== exp) begin
      errors++;
      $display("ERROR %s: wrote %h at address %b, read %h at address %b", name, exp, wa, got, ra);
    end
  endtask

  // bsg_mem_1r1w: asynchronous read
  logic a_w_v = 1'b0, a_r_v = 1'b0; logic [0:0] a_w_addr = '0, a_r_addr = '0; logic [7:0] a_w_data = '0, a_r_data;
  bsg_mem_1r1w #(.width_p(8), .els_p(1)) m_1r1w
    (.w_clk_i(clk), .w_reset_i(reset), .w_v_i(a_w_v), .w_addr_i(a_w_addr), .w_data_i(a_w_data)
     ,.r_v_i(a_r_v), .r_addr_i(a_r_addr), .r_data_o(a_r_data));

  // bsg_mem_1r1w_sync
  logic s_w_v = 1'b0, s_r_v = 1'b0; logic [0:0] s_w_addr = '0, s_r_addr = '0; logic [7:0] s_w_data = '0, s_r_data;
  bsg_mem_1r1w_sync #(.width_p(8), .els_p(1)) m_1r1w_sync
    (.clk_i(clk), .reset_i(reset), .w_v_i(s_w_v), .w_addr_i(s_w_addr), .w_data_i(s_w_data)
     ,.r_v_i(s_r_v), .r_addr_i(s_r_addr), .r_data_o(s_r_data));

  // bsg_mem_1rw_sync
  logic p_v = 1'b0, p_w = 1'b0; logic [0:0] p_addr = '0; logic [7:0] p_data = '0, p_q;
  bsg_mem_1rw_sync #(.width_p(8), .els_p(1)) m_1rw_sync
    (.clk_i(clk), .reset_i(reset), .v_i(p_v), .w_i(p_w), .addr_i(p_addr), .data_i(p_data), .data_o(p_q));

  // bsg_mem_1rw_sync_mask_write_bit
  logic b_v = 1'b0, b_w = 1'b0; logic [0:0] b_addr = '0; logic [7:0] b_data = '0, b_q;
  bsg_mem_1rw_sync_mask_write_bit #(.width_p(8), .els_p(1)) m_1rw_sync_mwb
    (.clk_i(clk), .reset_i(reset), .v_i(b_v), .w_i(b_w), .addr_i(b_addr), .data_i(b_data), .w_mask_i('1), .data_o(b_q));

  // bsg_mem_1rw_sync_mask_write_byte and bsg_mem_1rw_sync_mask_write_var,
  // which are built from bsg_mem_1rw_sync
  logic y_v = 1'b0, y_w = 1'b0; logic [0:0] y_addr = '0; logic [7:0] y_data = '0, y_q;
  bsg_mem_1rw_sync_mask_write_byte #(.data_width_p(8), .els_p(1)) m_1rw_sync_mwy
    (.clk_i(clk), .reset_i(reset), .v_i(y_v), .w_i(y_w), .addr_i(y_addr), .data_i(y_data), .write_mask_i(1'b1), .data_o(y_q));
  logic r_v = 1'b0, r_w = 1'b0; logic [0:0] r_addr = '0; logic [7:0] r_data = '0, r_q;
  bsg_mem_1rw_sync_mask_write_var #(.width_p(8), .mask_width_p(4), .els_p(1)) m_1rw_sync_mwv
    (.clk_i(clk), .reset_i(reset), .v_i(r_v), .w_i(r_w), .addr_i(r_addr), .data_i(r_data), .w_mask_i('1), .data_o(r_q));

  initial begin
    tick(); tick(); reset = 1'b0; tick();
    for (int wa = 0; wa < 2; wa++)
      for (int ra = 0; ra < 2; ra++) begin
        logic [7:0] d;
        d = 8'h11 + 8'(16*(2*wa+ra));
        // write cycle
        a_w_v = 1'b1; a_r_v = 1'b0; a_w_addr = wa; a_w_data = d;
        s_w_v = 1'b1; s_w_addr = wa; s_w_data = d; s_r_v = 1'b0;
        p_v = 1'b1; p_w = 1'b1; p_addr = wa; p_data = d;
        b_v = 1'b1; b_w = 1'b1; b_addr = wa; b_data = d;
        y_v = 1'b1; y_w = 1'b1; y_addr = wa; y_data = d;
        r_v = 1'b1; r_w = 1'b1; r_addr = wa; r_data = d;
        tick();
        // read cycle
        a_w_v = 1'b0; a_r_v = 1'b1; a_r_addr = ra;
        s_w_v = 1'b0; s_r_v = 1'b1; s_r_addr = ra;
        p_w = 1'b0; p_addr = ra;
        b_w = 1'b0; b_addr = ra;
        y_w = 1'b0; y_addr = ra;
        r_w = 1'b0; r_addr = ra;
        #1 check("bsg_mem_1r1w", a_r_data, d, wa, ra);
        tick();
        a_r_v = 1'b0; s_r_v = 1'b0; p_v = 1'b0; b_v = 1'b0; y_v = 1'b0; r_v = 1'b0;
        #1;
        check("bsg_mem_1r1w_sync", s_r_data, d, wa, ra);
        check("bsg_mem_1rw_sync", p_q, d, wa, ra);
        check("bsg_mem_1rw_sync_mask_write_bit", b_q, d, wa, ra);
        check("bsg_mem_1rw_sync_mask_write_byte", y_q, d, wa, ra);
        check("bsg_mem_1rw_sync_mask_write_var", r_q, d, wa, ra);
        tick();
      end
    $display("%0d checks, %0d errors", checks, errors);
    if (errors == 0) $display("[BSG_FINISH] bsg_mem els_p=1: the address does not matter");
    else $display("[BSG_FAIL] bsg_mem els_p=1: %0d errors", errors);
    $finish;
  end
endmodule
