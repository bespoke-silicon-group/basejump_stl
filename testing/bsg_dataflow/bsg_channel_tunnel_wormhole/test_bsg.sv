`include "bsg_defines.sv"
`include "bsg_noc_links.svh"

// Connects two bsg_channel_tunnel_wormhole instances back to back. Tunnel A
// sends wormhole packets on every channel to tunnel B, and B returns credits.
//
// Each configuration runs two phases:
//
// 1. Directed: A's channel 0 sends remote_credits_p+D+1 packets of
//    max_payload_flits_p payload flits each, where D = 2**lg_credit_decimation_p.
//    B's channel 0 consumer takes the first D-1 packets and the header of
//    packet D-1, whose dequeue returns a batch of D credits, and then stalls,
//    mid-packet, until B's channel 1 consumer has received a packet with one
//    payload flit that A's channel 1 sends later. The channels are
//    independent, so channel 1's packet must get through.
// 2. Random: every channel sends packets of random length with random gaps,
//    and B's consumers stall at random, sometimes for a long time.
//
// Every cycle, the test checks that neither tunnel refuses a flit on its
// multiplexed input. Each channel's credits cover its buffering, so the
// receive buffers should never fill up (implication 3 in the header comment
// of bsg_channel_tunnel_wormhole). The consumers check every flit, in order.

module test_wh_pair
 #(parameter config_id_p             = 0
  ,parameter width_p                 = 16
  ,parameter len_width_p             = 4
  ,parameter num_in_p                = 2
  ,parameter remote_credits_p        = 2
  ,parameter max_payload_flits_p     = 3
  ,parameter lg_credit_decimation_p  = 0
  ,parameter use_pseudo_large_fifo_p = 1
  ,parameter random_packets_p        = 200
  )
  (input clk_i
  ,input reset_i
  ,output logic done_o
  );

  localparam x_cord_width_p   = 1;
  localparam y_cord_width_p   = 1;
  localparam reserved_width_p = 2;
  localparam data_width_lp    = width_p-reserved_width_p-x_cord_width_p
                                -y_cord_width_p-len_width_p;
  localparam link_width_lp    = `bsg_ready_and_link_sif_width(width_p);

  // Phase 1: channel 0 sends this many packets, channel 1 sends one.
  localparam decimation_lp       = 1 << lg_credit_decimation_p;
  localparam directed_packets_lp = remote_credits_p+decimation_lp+1;
  // Channel 1 starts sending once channel 0 has had time to fill the buffers.
  localparam ch1_start_cycle_lp  = 40*(max_payload_flits_p+1)*directed_packets_lp;
  // Time allowed for channel 1's packet to arrive after it starts sending.
  localparam ch1_timeout_lp      = 1000;
  localparam timeout_cycles_lp   = 200000;

  `declare_bsg_header_flit_s(width_p, reserved_width_p, x_cord_width_p, y_cord_width_p, len_width_p, header_flit_s);
  `declare_bsg_ready_and_link_sif_s(width_p, link_sif_s);

  // Packet contents are a function of (channel, sequence number), so that the
  // consumer can recompute what it expects.
  function automatic int unsigned mix(int unsigned a);
    a = a ^ (a >> 16);
    a = a * 32'h7feb352d;
    a = a ^ (a >> 15);
    a = a * 32'h846ca68b;
    a = a ^ (a >> 16);
    return a;
  endfunction

  function automatic int unsigned pkt_len(int c, int s);
    if (c == 0 && s < directed_packets_lp) return max_payload_flits_p;
    if (c == 1 && s == 0)                  return 1;
    return mix(config_id_p*65536 + c*4096 + s) % (max_payload_flits_p+1);
  endfunction

  function automatic logic [width_p-1:0] flit(int c, int s, int k);
    header_flit_s h;
    if (k == 0)
      begin
        h          = '0;
        h.len      = len_width_p'(pkt_len(c, s));
        h.data     = data_width_lp'(mix(s*16 + c));
        return h;
      end
    return width_p'(mix(config_id_p*1000003 + c*65537 + s*257 + k));
  endfunction

  function automatic int total_packets(int c);
    return random_packets_p + ((c == 0) ? directed_packets_lp
                             : (c == 1) ? 1 : 0);
  endfunction

  function automatic int first_random_packet(int c);
    return (c == 0) ? directed_packets_lp : (c == 1) ? 1 : 0;
  endfunction

  // Tunnels

  logic [width_p-1:0] a2b_data, b2a_data;
  logic a2b_v, b2a_v, a_ready_and, b_ready_and;
  link_sif_s [num_in_p-1:0] a_link_li, a_link_lo, b_link_li, b_link_lo;

  bsg_channel_tunnel_wormhole
 #(.width_p                (width_p)
  ,.x_cord_width_p         (x_cord_width_p)
  ,.y_cord_width_p         (y_cord_width_p)
  ,.len_width_p            (len_width_p)
  ,.reserved_width_p       (reserved_width_p)
  ,.num_in_p               (num_in_p)
  ,.remote_credits_p       (remote_credits_p)
  ,.max_payload_flits_p    (max_payload_flits_p)
  ,.lg_credit_decimation_p (lg_credit_decimation_p)
  ,.use_pseudo_large_fifo_p(use_pseudo_large_fifo_p)
  ) a
  (.clk_i            (clk_i)
  ,.reset_i          (reset_i)
  ,.multi_data_i     (b2a_data)
  ,.multi_v_i        (b2a_v)
  ,.multi_ready_and_o(a_ready_and)
  ,.multi_data_o     (a2b_data)
  ,.multi_v_o        (a2b_v)
  ,.multi_yumi_i     (a2b_v & b_ready_and)
  ,.link_i           (a_link_li)
  ,.link_o           (a_link_lo)
  );

  bsg_channel_tunnel_wormhole
 #(.width_p                (width_p)
  ,.x_cord_width_p         (x_cord_width_p)
  ,.y_cord_width_p         (y_cord_width_p)
  ,.len_width_p            (len_width_p)
  ,.reserved_width_p       (reserved_width_p)
  ,.num_in_p               (num_in_p)
  ,.remote_credits_p       (remote_credits_p)
  ,.max_payload_flits_p    (max_payload_flits_p)
  ,.lg_credit_decimation_p (lg_credit_decimation_p)
  ,.use_pseudo_large_fifo_p(use_pseudo_large_fifo_p)
  ) b
  (.clk_i            (clk_i)
  ,.reset_i          (reset_i)
  ,.multi_data_i     (a2b_data)
  ,.multi_v_i        (a2b_v)
  ,.multi_ready_and_o(b_ready_and)
  ,.multi_data_o     (b2a_data)
  ,.multi_v_o        (b2a_v)
  ,.multi_yumi_i     (b2a_v & a_ready_and)
  ,.link_i           (b_link_li)
  ,.link_o           (b_link_lo)
  );

  // Producers on A and consumers on B

  integer cycle_r;
  logic   random_phase;
  integer src_pkt   [num_in_p-1:0];
  integer src_flit  [num_in_p-1:0];
  integer dst_pkt   [num_in_p-1:0];
  integer dst_flit  [num_in_p-1:0];
  integer stall_r   [num_in_p-1:0];
  logic   src_gap_r [num_in_p-1:0];
  logic   dst_rand_r[num_in_p-1:0];
  logic   src_v     [num_in_p-1:0];
  logic   dst_ready [num_in_p-1:0];

  assign random_phase = (dst_pkt[0] >= directed_packets_lp) && (dst_pkt[1] >= 1);

  genvar c;
  for (c = 0; c < num_in_p; c++)
  begin: ch

    always_comb
      begin
        if (src_pkt[c] >= total_packets(c))
          src_v[c] = 1'b0;
        else if (src_pkt[c] < first_random_packet(c))
          src_v[c] = (c == 0) || (cycle_r >= ch1_start_cycle_lp);
        else
          src_v[c] = random_phase & ~src_gap_r[c];

        if (!random_phase)
          // Channel 0 stops after the header of packet D-1 until channel 1's
          // packet arrives.
          dst_ready[c] = (c != 0) || (dst_pkt[1] >= 1)
                         || (dst_pkt[0] < decimation_lp-1)
                         || (dst_pkt[0] == decimation_lp-1 && dst_flit[0] == 0);
        else
          dst_ready[c] = (stall_r[c] == 0) & dst_rand_r[c];
      end

    assign a_link_li[c].v             = src_v[c];
    assign a_link_li[c].data          = flit(c, src_pkt[c], src_flit[c]);
    assign a_link_li[c].ready_and_rev = 1'b1;

    assign b_link_li[c].v             = 1'b0;
    assign b_link_li[c].data          = '0;
    assign b_link_li[c].ready_and_rev = dst_ready[c];

    always_ff @(posedge clk_i)
      if (reset_i)
        begin
          src_pkt[c]    <= 0;
          src_flit[c]   <= 0;
          dst_pkt[c]    <= 0;
          dst_flit[c]   <= 0;
          stall_r[c]    <= 0;
          src_gap_r[c]  <= 1'b0;
          dst_rand_r[c] <= 1'b1;
        end
      else
        begin
          src_gap_r[c]  <= ($urandom % 4) == 0;
          dst_rand_r[c] <= ($urandom % 4) != 0;

          if (stall_r[c] != 0)
            stall_r[c] <= stall_r[c] - 1;
          else if (random_phase && ($urandom % 64) == 0)
            stall_r[c] <= $urandom % (4*(remote_credits_p+2)*(max_payload_flits_p+1));

          if (src_v[c] && a_link_lo[c].ready_and_rev)
            if (src_flit[c] == pkt_len(c, src_pkt[c]))
              begin
                src_flit[c] <= 0;
                src_pkt[c]  <= src_pkt[c] + 1;
              end
            else
              src_flit[c] <= src_flit[c] + 1;

          if (b_link_lo[c].v && dst_ready[c])
            begin
              if (dst_pkt[c] >= total_packets(c))
                $fatal(1, "[BSG_ERROR] config %0d channel %0d: unexpected flit %h",
                       config_id_p, c, b_link_lo[c].data);
              else if (b_link_lo[c].data != flit(c, dst_pkt[c], dst_flit[c]))
                $fatal(1, "[BSG_ERROR] config %0d channel %0d packet %0d flit %0d: got %h, expected %h",
                       config_id_p, c, dst_pkt[c], dst_flit[c],
                       b_link_lo[c].data, flit(c, dst_pkt[c], dst_flit[c]));

              if (dst_flit[c] == pkt_len(c, dst_pkt[c]))
                begin
                  dst_flit[c] <= 0;
                  dst_pkt[c]  <= dst_pkt[c] + 1;
                end
              else
                dst_flit[c] <= dst_flit[c] + 1;
            end

          // Nothing travels from B to A except credits.
          if (a_link_lo[c].v)
            $fatal(1, "[BSG_ERROR] config %0d channel %0d: A delivered a flit, but B sends none",
                   config_id_p, c);
        end
  end

  // Checks that span channels

  logic [num_in_p-1:0] ch_done;
  for (c = 0; c < num_in_p; c++)
    assign ch_done[c] = (dst_pkt[c] == total_packets(c));

  always_ff @(posedge clk_i)
    if (reset_i)
      begin
        cycle_r <= 0;
        done_o  <= 1'b0;
      end
    else
      begin
        cycle_r <= cycle_r + 1;

        if (a2b_v && !b_ready_and)
          $fatal(1, "[BSG_ERROR] config %0d cycle %0d: tunnel B refused flit %h on its multiplexed input",
                 config_id_p, cycle_r, a2b_data);
        if (b2a_v && !a_ready_and)
          $fatal(1, "[BSG_ERROR] config %0d cycle %0d: tunnel A refused flit %h on its multiplexed input",
                 config_id_p, cycle_r, b2a_data);

        if (dst_pkt[1] < 1 && cycle_r == ch1_start_cycle_lp + ch1_timeout_lp)
          $fatal(1, "[BSG_ERROR] config %0d: deadlock, channel 1's packet did not arrive within %0d cycles while channel 0's consumer waited for it",
                 config_id_p, ch1_timeout_lp);

        if (cycle_r == timeout_cycles_lp && !done_o)
          $fatal(1, "[BSG_ERROR] config %0d: timeout, packets received per channel: %p",
                 config_id_p, dst_pkt);

        if (&ch_done && !done_o)
          begin
            done_o <= 1'b1;
            $display("config %0d: width_p=%0d num_in_p=%0d remote_credits_p=%0d max_payload_flits_p=%0d lg_credit_decimation_p=%0d use_pseudo_large_fifo_p=%0d: %0d packets in %0d cycles",
                     config_id_p, width_p, num_in_p, remote_credits_p, max_payload_flits_p,
                     lg_credit_decimation_p, use_pseudo_large_fifo_p,
                     directed_packets_lp + 1 + num_in_p*random_packets_p, cycle_r);
          end
      end

endmodule

module test_bsg;

  localparam num_configs_lp = 7;

  logic clk, reset;
  logic [num_configs_lp-1:0] done;

  bsg_nonsynth_clock_gen #(.cycle_time_p(10)) clock_gen (.o(clk));

  initial
    begin
      reset = 1'b1;
      repeat (4) @(posedge clk);
      reset = 1'b0;
    end

  // The default FIFO (bsg_fifo_1r1w_pseudo_large).
  test_wh_pair #(.config_id_p(0), .len_width_p(2), .remote_credits_p(1), .max_payload_flits_p(3)) t0 (.clk_i(clk), .reset_i(reset), .done_o(done[0]));
  test_wh_pair #(.config_id_p(1), .len_width_p(2), .remote_credits_p(2), .max_payload_flits_p(3)) t1 (.clk_i(clk), .reset_i(reset), .done_o(done[1]));
  test_wh_pair #(.config_id_p(2), .len_width_p(3), .remote_credits_p(4), .max_payload_flits_p(7), .lg_credit_decimation_p(1), .num_in_p(3)) t2 (.clk_i(clk), .reset_i(reset), .done_o(done[2]));
  test_wh_pair #(.config_id_p(3), .len_width_p(4), .remote_credits_p(3), .max_payload_flits_p(10), .lg_credit_decimation_p(1)) t3 (.clk_i(clk), .reset_i(reset), .done_o(done[3]));

  // bsg_fifo_1r1w_large, which needs an even number of elements.
  test_wh_pair #(.config_id_p(4), .len_width_p(2), .remote_credits_p(2), .max_payload_flits_p(3), .use_pseudo_large_fifo_p(0)) t4 (.clk_i(clk), .reset_i(reset), .done_o(done[4]));
  test_wh_pair #(.config_id_p(5), .len_width_p(4), .remote_credits_p(2), .max_payload_flits_p(9), .use_pseudo_large_fifo_p(0)) t5 (.clk_i(clk), .reset_i(reset), .done_o(done[5]));
  test_wh_pair #(.config_id_p(6), .len_width_p(4), .remote_credits_p(4), .max_payload_flits_p(12), .lg_credit_decimation_p(2), .num_in_p(3), .use_pseudo_large_fifo_p(0)) t6 (.clk_i(clk), .reset_i(reset), .done_o(done[6]));

  always @(posedge clk)
    if (&done)
      begin
        $display("[BSG_FINISH] bsg_channel_tunnel_wormhole: all %0d configurations passed", num_configs_lp);
        $finish;
      end

endmodule
