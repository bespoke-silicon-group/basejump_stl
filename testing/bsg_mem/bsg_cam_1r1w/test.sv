// Test of bsg_cam_1r1w and bsg_cam_1r1w_sync: an entry, once written, must
// stay readable until a later write replaces it or a nuke clears it.
//
// Each CAM is filled with els_p distinct tags, left idle for a few cycles
// with w_v_i low (and random values on the write tag and data inputs), and
// then every tag is read back. The reads are interleaved with idle cycles
// too, since a read updates the replacement state. The CAM is then nuked
// and every tag must miss.

module check_cam #(parameter els_p = 4, parameter sync_p = 0);

  localparam tag_width_lp  = 8;
  localparam data_width_lp = 8;

  logic clk = 1'b0, reset = 1'b1;
  logic w_v_li = 1'b0, w_nuke_li = 1'b0, r_v_li = 1'b0;
  logic [tag_width_lp-1:0]  w_tag_li = '0, r_tag_li = '0;
  logic [data_width_lp-1:0] w_data_li = '0;
  logic [data_width_lp-1:0] r_data_lo;
  logic r_v_lo;

  if (sync_p) begin : s
    bsg_cam_1r1w_sync #(.els_p(els_p), .tag_width_p(tag_width_lp), .data_width_p(data_width_lp)) dut
      (.clk_i(clk), .reset_i(reset)
       ,.w_v_i(w_v_li), .w_nuke_i(w_nuke_li), .w_tag_i(w_tag_li), .w_data_i(w_data_li)
       ,.r_v_i(r_v_li), .r_tag_i(r_tag_li), .r_data_o(r_data_lo), .r_v_o(r_v_lo));
  end else begin : a
    bsg_cam_1r1w #(.els_p(els_p), .tag_width_p(tag_width_lp), .data_width_p(data_width_lp)) dut
      (.clk_i(clk), .reset_i(reset)
       ,.w_v_i(w_v_li), .w_nuke_i(w_nuke_li), .w_tag_i(w_tag_li), .w_data_i(w_data_li)
       ,.r_v_i(r_v_li), .r_tag_i(r_tag_li), .r_data_o(r_data_lo), .r_v_o(r_v_lo));
  end

  int checks = 0, errors = 0;

  task automatic tick();
    #5 clk = 1'b1; #5 clk = 1'b0;
  endtask

  // one idle cycle: no write, random values on the write inputs
  task automatic idle();
    w_v_li = 1'b0; w_nuke_li = 1'b0; r_v_li = 1'b0;
    w_tag_li = $urandom; w_data_li = $urandom;
    tick();
  endtask

  // read a tag and compare with the expected hit and data
  task automatic read_check(logic [tag_width_lp-1:0] tag, logic hit, logic [data_width_lp-1:0] data);
    w_v_li = 1'b0; w_nuke_li = 1'b0;
    r_v_li = 1'b1; r_tag_li = tag;
    if (sync_p) begin tick(); r_v_li = 1'b0; end
    #1;
    checks++;
    if (r_v_lo !== hit || (hit && r_data_lo !== data)) begin
      errors++;
      $display("ERROR els_p=%0d sync_p=%0d: tag %h read r_v_o=%b r_data_o=%h, expected r_v_o=%b r_data_o=%h",
               els_p, sync_p, tag, r_v_lo, r_data_lo, hit, data);
    end
    if (!sync_p) tick();
    r_v_li = 1'b0;
  endtask

  function automatic logic [tag_width_lp-1:0]  tag_f(int i);  return 8'h40 + i; endfunction
  function automatic logic [data_width_lp-1:0] data_f(int i); return 8'hA0 ^ (8'(i) * 8'd37); endfunction

  initial begin
    tick(); tick(); reset = 1'b0; tick();
    // fill every entry
    for (int i = 0; i < els_p; i++) begin
      w_v_li = 1'b1; w_nuke_li = 1'b0; w_tag_li = tag_f(i); w_data_li = data_f(i);
      tick();
    end
    // idle, then read every tag back, with idle cycles between the reads
    repeat (3) idle();
    for (int i = 0; i < els_p; i++) begin
      read_check(tag_f(i), 1'b1, data_f(i));
      repeat (2) idle();
    end
    // read them all again
    for (int i = els_p-1; i >= 0; i--) read_check(tag_f(i), 1'b1, data_f(i));
    // nuke: every tag must miss
    w_v_li = 1'b1; w_nuke_li = 1'b1; tick();
    idle();
    for (int i = 0; i < els_p; i++) read_check(tag_f(i), 1'b0, '0);
  end
endmodule

module test;
  check_cam #(.els_p(1), .sync_p(0)) a1();
  check_cam #(.els_p(2), .sync_p(0)) a2();
  check_cam #(.els_p(4), .sync_p(0)) a4();
  check_cam #(.els_p(8), .sync_p(0)) a8();
  check_cam #(.els_p(2), .sync_p(1)) s2();
  check_cam #(.els_p(4), .sync_p(1)) s4();

  initial begin
    #2000;
    begin
      int checks, errors;
      checks = a1.checks + a2.checks + a4.checks + a8.checks + s2.checks + s4.checks;
      errors = a1.errors + a2.errors + a4.errors + a8.errors + s2.errors + s4.errors;
      $display("%0d checks, %0d errors", checks, errors);
      if (errors == 0) $display("[BSG_FINISH] bsg_cam_1r1w: entries stay until replaced or nuked");
      else $display("[BSG_FAIL] bsg_cam_1r1w: %0d errors", errors);
    end
    $finish;
  end
endmodule
