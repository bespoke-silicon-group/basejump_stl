// Test of bsg_link_ddr_upstream/bsg_link_ddr_downstream with two channels
// whose tokens arrive with different delays.
//
// On a board each channel's token is a separate wire. The upstream uses each
// token as its own clock because the token's phase is unknown, so the tokens
// of different channels may arrive at different times. Here channel 0's
// token is connected directly and channel 1's goes through a delay line of
// token_delay_p downstream core clock cycles. Each link carries a
// deterministic sequence of words, offered and consumed with stalls, and the
// receiver checks every word. Links with delays 0, 1 and 3 are checked.

module link_with_token_skew
 #(parameter token_delay_p = 1
  ,parameter words_p       = 400
  )
  (output logic done_o
  ,output int   errors_o
  );

  localparam width_lp = 16, channel_width_lp = 4, num_channels_lp = 2;
  localparam lg_fifo_depth_lp = 3, lg_credit_to_token_decimation_lp = 1;

  // free-running clocks with unrelated periods; the receiver is slowest
  logic up_core_clk = 0, up_io_clk = 0, down_core_clk = 0;
  always #2 up_core_clk   = ~up_core_clk;
  always #3 up_io_clk     = ~up_io_clk;
  always #7 down_core_clk = ~down_core_clk;

  logic up_core_reset = 1, up_io_reset = 1, down_core_reset = 1;
  logic async_token_reset = 0, down_io_reset_async = 1;

  logic [width_lp-1:0] core_data_li, core_data_lo;
  logic core_valid_li, core_ready_lo, core_valid_lo, core_yumi_li;

  logic [num_channels_lp-1:0] link_clk, link_v, token_down, token_up;
  logic [num_channels_lp-1:0][channel_width_lp-1:0] link_data;

  bsg_link_ddr_upstream
 #(.width_p(width_lp)
  ,.channel_width_p(channel_width_lp)
  ,.num_channels_p(num_channels_lp)
  ,.lg_fifo_depth_p(lg_fifo_depth_lp)
  ,.lg_credit_to_token_decimation_p(lg_credit_to_token_decimation_lp)
  ) uplink
  (.core_clk_i         (up_core_clk)
  ,.core_link_reset_i  (up_core_reset)
  ,.core_data_i        (core_data_li)
  ,.core_valid_i       (core_valid_li)
  ,.core_ready_o       (core_ready_lo)
  ,.io_clk_i           (up_io_clk)
  ,.io_link_reset_i    (up_io_reset)
  ,.async_token_reset_i(async_token_reset)
  ,.io_clk_r_o         (link_clk)
  ,.io_data_r_o        (link_data)
  ,.io_valid_r_o       (link_v)
  ,.token_clk_i        (token_up)
  );

  logic [num_channels_lp-1:0] down_io_reset;
  for (genvar i = 0; i < num_channels_lp; i++)
  begin: rst
    bsg_sync_sync #(.width_p(1)) bss
    (.oclk_i     (link_clk[i])
    ,.iclk_data_i(down_io_reset_async)
    ,.oclk_data_o(down_io_reset[i])
    );
  end

  bsg_link_ddr_downstream
 #(.width_p(width_lp)
  ,.channel_width_p(channel_width_lp)
  ,.num_channels_p(num_channels_lp)
  ,.lg_fifo_depth_p(lg_fifo_depth_lp)
  ,.lg_credit_to_token_decimation_p(lg_credit_to_token_decimation_lp)
  ) downlink
  (.core_clk_i       (down_core_clk)
  ,.core_link_reset_i(down_core_reset)
  ,.core_data_o      (core_data_lo)
  ,.core_valid_o     (core_valid_lo)
  ,.core_yumi_i      (core_yumi_li)
  ,.io_link_reset_i  (down_io_reset)
  ,.io_clk_i         (link_clk)
  ,.io_data_i        (link_data)
  ,.io_valid_i       (link_v)
  ,.core_token_r_o   (token_down)
  );

  // board skew: channel 1's token arrives token_delay_p cycles late
  logic [7:0] token1_dly = '0;
  always @(posedge down_core_clk)
    token1_dly <= {token1_dly[6:0], token_down[1]};
  assign token_up[0] = token_down[0];
  assign token_up[1] = (token_delay_p == 0) ? token_down[1] : token1_dly[token_delay_p-1];

  function automatic logic [width_lp-1:0] word(int k);
    return width_lp'(k * 16'h1357 + 16'h0101);
  endfunction

  // sender: offers word k on some cycles and holds it until accepted
  int sent = 0, received = 0, errors = 0;
  logic errors_o_timeout = 0;
  logic go = 0;
  logic [15:0] lfsr_s = 16'hace1, lfsr_r = 16'h1d2b;
  assign core_valid_li = go & lfsr_s[0] & (sent < words_p);
  assign core_data_li  = word(sent);
  always @(posedge up_core_clk)
    if (go) begin
      if (core_valid_li & core_ready_lo) sent <= sent + 1;
      if (~core_valid_li | core_ready_lo)
        lfsr_s <= {lfsr_s[14:0], lfsr_s[15] ^ lfsr_s[13] ^ lfsr_s[12] ^ lfsr_s[10]};
    end

  // receiver: takes a word on some cycles and checks it
  assign core_yumi_li = go & core_valid_lo & (lfsr_r[1] | lfsr_r[0]);
  always @(posedge down_core_clk)
    if (go) begin
      lfsr_r <= {lfsr_r[14:0], lfsr_r[15] ^ lfsr_r[13] ^ lfsr_r[12] ^ lfsr_r[10]};
      if (core_yumi_li) begin
        if (core_data_lo !== word(received)) begin
          if (errors < 3)
            $display("token delay %0d: word %0d is %h, expected %h",
                     token_delay_p, received, core_data_lo, word(received));
          errors <= errors + 1;
        end
        received <= received + 1;
      end
    end

  assign errors_o = errors;

  // reset sequence from the bsg_link_ddr_upstream header and
  // testing/bsg_link/bsg_link_ddr_tester.sv
  initial begin
    done_o = 0;
    #200 async_token_reset = 1;
    #50  async_token_reset = 0;
    #200 @(posedge up_io_clk);     #1 up_io_reset = 0;
    #200 @(posedge up_io_clk);     #1 down_io_reset_async = 0;
    #200 @(posedge up_core_clk);   #1 up_core_reset = 0;
         @(posedge down_core_clk); #1 down_core_reset = 0;
    #100 @(posedge up_core_clk);   #1 go = 1;
    wait (received >= words_p);
    #100 done_o = 1;
  end

  // a lost word would stall the receiver: give up after a generous time
  initial begin
    #400000;
    if (!done_o) begin
      $display("token delay %0d: timed out with %0d of %0d words received",
               token_delay_p, received, words_p);
      errors_o_timeout = 1;
      done_o = 1;
    end
  end
endmodule

module test;

  logic [2:0] done;
  int errors [3];

  link_with_token_skew #(.token_delay_p(0)) skew0 (.done_o(done[0]), .errors_o(errors[0]));
  link_with_token_skew #(.token_delay_p(1)) skew1 (.done_o(done[1]), .errors_o(errors[1]));
  link_with_token_skew #(.token_delay_p(3)) skew3 (.done_o(done[2]), .errors_o(errors[2]));

  initial begin
    wait (&done);
    if (errors[0] == 0 && errors[1] == 0 && errors[2] == 0
        && !skew0.errors_o_timeout && !skew1.errors_o_timeout && !skew3.errors_o_timeout) begin
      $display("[BSG_PASS] all words delivered in order with token delays 0, 1 and 3");
      $display("[BSG_FINISH] bsg_link_ddr multichannel test");
    end
    else
      $display("[BSG_FAIL] errors: delay 0: %0d, delay 1: %0d, delay 3: %0d",
               errors[0], errors[1], errors[2]);
    $finish;
  end

endmodule
