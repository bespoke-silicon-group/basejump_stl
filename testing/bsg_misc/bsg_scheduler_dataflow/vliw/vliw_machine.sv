// A small dynamically scheduled machine, to exercise bsg_scheduler_dataflow
// the way a processor would use it.
//
// An instruction has ops_p operations, one for each functional unit. Unit k
// takes latency_p[k] cycles and can start an operation every cycle. An
// operation computes
//
//   dst = imm + src[0] + 2*src[1] + ...
//
// where each source is optional. The registers are in ops_p partitions of
// regs_p registers. Operation k writes a register of partition k, and reads
// registers of any partition. All the operations of an instruction read the
// registers as they were before the instruction. There are no branches.
//
// The registers are renamed. Because only unit k writes partition k,
// everything a write needs is per unit and has one port: a bank of phys_p
// physical registers, the map from the registers of the partition to the
// physical registers that hold their newest values, the free list, and a
// reorder FIFO. A tag is a unit and a physical register of its bank. Reads
// cross partitions: a source may name any partition, every scheduler listens
// to the wakeup tags of all the units, and a unit can take a bypassed value
// from any unit.
//
// What an operation of unit k does, with L = latency_p[k]:
//
//   insert  its sources are looked up in the maps; its destination gets a
//           free physical register, and it gets a place in the reorder FIFO
//   t       scheduler k selects it and returns its source tags; the payload
//           memory returns the rest
//   t+1     it reads its sources and enters the unit
//   t+L-1   its destination tag goes out on wakeup port k
//   t+L+1   its result is at the output of the unit, and is written to the
//           bank, where it can be read from t+L+2 on; the reorder FIFO
//           records that it is done
//   retire  once every operation of its instruction, and of the instructions
//           before it, is done: the physical register that held the old
//           value of its destination is freed
//
// An operation that the tag wakes up is selected in t+L at the earliest, and
// then reads in t+L+1, one cycle before the bank has the value. That is the
// case selected_bypass_o reports, and the operation takes the value from the
// output of the unit instead. So an operation enters its unit as the result
// it needs leaves the unit that computes it.

`include "bsg_defines.sv"

module vliw_machine
  #(parameter `BSG_INV_PARAM(ops_p)      // operations in an instruction
    , parameter `BSG_INV_PARAM(regs_p)   // registers in a partition
    , parameter `BSG_INV_PARAM(phys_p)   // physical registers in a bank, more than regs_p
    , parameter `BSG_INV_PARAM(width_p)  // width of a register
    , parameter `BSG_INV_PARAM(els_p)    // entries of each scheduler
    , parameter `BSG_INV_PARAM(window_p) // instructions that can be in flight
    // latency of each functional unit, 1 or more
    , parameter [ops_p-1:0][31:0] `BSG_INV_PARAM(latency_p)
    , parameter srcs_p = 2               // sources of an operation
    , localparam part_width_lp = `BSG_SAFE_CLOG2(ops_p)
    , localparam reg_width_lp  = `BSG_SAFE_CLOG2(regs_p)
    , localparam idx_width_lp  = `BSG_SAFE_CLOG2(phys_p)
    )
   (input clk_i
    , input reset_i

    // an instruction; op_v_i says which units have an operation in it. a
    // source is a partition and a register of it, which an earlier
    // instruction must have written; the destination of operation k is a
    // register of partition k.
    , input                                            v_i
    , input [ops_p-1:0]                                op_v_i
    , input [ops_p-1:0][reg_width_lp-1:0]              dst_i
    , input [ops_p-1:0][srcs_p-1:0]                    src_v_i
    , input [ops_p-1:0][srcs_p-1:0][part_width_lp-1:0] src_part_i
    , input [ops_p-1:0][srcs_p-1:0][reg_width_lp-1:0]  src_i
    , input [ops_p-1:0][width_p-1:0]                   imm_i
    , output                                           yumi_o

    // the writes to the banks: unit k writes a physical register of bank k
    , output [ops_p-1:0]                               w_v_o
    , output [ops_p-1:0][idx_width_lp-1:0]             w_idx_o
    , output [ops_p-1:0][width_p-1:0]                  w_data_o

    // the operations of the oldest instruction retire
    , output [ops_p-1:0]                               retire_v_o
    );

  localparam rob_width_lp = `BSG_SAFE_CLOG2(window_p);

  typedef struct packed {
    logic [part_width_lp-1:0] part;
    logic [idx_width_lp-1:0]  idx;
  } tag_s;

  // what the payload memory holds for an operation. the scheduler has its
  // source tags.
  typedef struct packed {
    logic [rob_width_lp-1:0] rob_id;  // its place in the reorder FIFO
    logic [idx_width_lp-1:0] dst;     // the physical register for its result
    logic [srcs_p-1:0]       src_v;
    logic [width_p-1:0]      imm;
  } op_s;

  // the state of a partition that the other units read
  logic [ops_p-1:0][regs_p-1:0] mapped_r;   // the register has been written
  logic [ops_p-1:0][phys_p-1:0] pending_r;  // the tag has yet to go out on the wakeup port
  // map_src[p][k][s]: where partition p has the register that source s of
  // operation k names
  logic [ops_p-1:0][ops_p-1:0][srcs_p-1:0][idx_width_lp-1:0] map_src;

  logic [ops_p-1:0] room;       // scheduler has a free entry
  logic [ops_p-1:0] reg_avail;  // bank has a free physical register
  logic [ops_p-1:0] head_done;  // the oldest operation of the unit is done

  logic [ops_p-1:0] sel_v;      // scheduler selects an operation
  op_s  [ops_p-1:0] sel;
  tag_s [ops_p-1:0] wakeup_tag; // the wakeup ports
  logic [ops_p-1:0] wakeup_v;

  // the reads of the banks: for each source of each unit, in every bank
  logic [ops_p-1:0][srcs_p-1:0]                        rd_v;
  tag_s [ops_p-1:0][srcs_p-1:0]                        rd_tag;
  logic [ops_p-1:0][ops_p-1:0][srcs_p-1:0][width_p-1:0] bank_r_data;  // [bank][unit][source]

  initial
    begin
      assert (phys_p > regs_p)
        else $fatal(1, "%m: phys_p must be more than regs_p");
      assert (window_p >= 2)
        else $fatal(1, "%m: window_p must be 2 or more");
      for (integer k = 0; k < ops_p; k++)
        assert (latency_p[k] >= 1)
          else $fatal(1, "%m: latency_p[%0d] must be 1 or more", k);
    end

  always_ff @(negedge clk_i)
    if (reset_i === 1'b0 && v_i)
      for (integer k = 0; k < ops_p; k++)
        if (op_v_i[k])
          begin
            assert (32'(dst_i[k]) < regs_p)
              else $error("%m: operation %0d writes register %0d, and there are %0d", k, dst_i[k], regs_p);

            for (integer s = 0; s < srcs_p; s++)
              if (src_v_i[k][s])
                assert (32'(src_part_i[k][s]) < ops_p && 32'(src_i[k][s]) < regs_p
                        && mapped_r[src_part_i[k][s]][src_i[k][s]])
                  else $error("%m: source %0d of operation %0d names a register that does not exist or has not been written"
                              , s, k);
          end

  // The order of the instructions in flight: which units each one uses. The
  // oldest instruction retires when the oldest operation of each of those
  // units is done. The units cannot retire on their own: an operation of
  // another unit, from an older instruction, may still have to read the
  // register that a retirement frees.
  logic             order_ready, oldest_v, retire_inst;
  logic [ops_p-1:0] oldest_ops;

  bsg_fifo_1r1w_small_unhardened #(.width_p(ops_p)
                                   ,.els_p(window_p)
                                   ) order
    (.clk_i(clk_i)
     ,.reset_i(reset_i)

     ,.v_i(yumi_o)
     ,.ready_param_o(order_ready)
     ,.data_i(op_v_i)

     ,.v_o(oldest_v)
     ,.data_o(oldest_ops)
     ,.yumi_i(retire_inst)
     );

  assign retire_inst = oldest_v & (&(head_done | ~oldest_ops));
  assign retire_v_o  = oldest_ops & {ops_p{retire_inst}};

  // all the operations of an instruction enter together, when the window
  // has room and each operation has an entry in its scheduler and a physical
  // register. the reorder FIFOs are as deep as the window, so they have room
  // whenever it does.
  assign yumi_o = v_i & ~reset_i & order_ready & (&(~op_v_i | (room & reg_avail)));

  for (genvar k = 0; k < ops_p; k++)
    begin : unit
      localparam latency_lp = latency_p[k];

      wire insert = yumi_o & op_v_i[k];

      // the free list of the bank
      logic [phys_p-1:0]       new_one_hot, free_one_hot;
      logic [idx_width_lp-1:0] new_idx;

      bsg_id_pool_dealloc_alloc_one_hot #(.els_p(phys_p)) free_list
        (.clk_i(clk_i)
         ,.reset_i(reset_i)
         ,.active_ids_r_o()
         ,.alloc_id_one_hot_o(new_one_hot)
         ,.alloc_id_v_o(reg_avail[k])
         ,.alloc_yumi_i(insert)
         ,.dealloc_ids_i(free_one_hot)
         );

      bsg_encode_one_hot #(.width_p(phys_p)) new_encode
        (.i(new_one_hot)
         ,.addr_o(new_idx)
         ,.v_o()
         );

      // the map of the partition. the sources of an instruction read it
      // before the instruction writes it; the last read port is for the
      // physical register that held the old value of the destination.
      logic [idx_width_lp-1:0] old_idx;

      bsg_mem_multiport #(.width_p(idx_width_lp)
                          ,.els_p(regs_p)
                          ,.read_ports_p(ops_p*srcs_p+1)
                          ,.write_ports_p(1)
                          ,.read_write_same_addr_p(1)
                          ) map
        (.w_clk_i(clk_i)
         ,.w_reset_i(reset_i)

         ,.w_v_i(insert)
         ,.w_addr_i(insert ? dst_i[k] : '0)
         ,.w_data_i(new_idx)

         ,.r_v_i({(ops_p*srcs_p+1){1'b1}})
         ,.r_addr_i({dst_i[k], src_i})
         ,.r_data_o({old_idx, map_src[k]})
         );

      logic [regs_p-1:0] map_one_hot;

      bsg_decode_with_v #(.num_out_p(regs_p)) map_decode
        (.i(dst_i[k])
         ,.v_i(insert)
         ,.o(map_one_hot)
         );

      bsg_dff_reset_set_clear #(.width_p(regs_p)) mapped
        (.clk_i(clk_i)
         ,.reset_i(reset_i)
         ,.set_i(map_one_hot)
         ,.clear_i('0)
         ,.data_o(mapped_r[k])
         );

      // a physical register is pending from the insertion of the operation
      // that writes it until its tag goes out on the wakeup port
      logic [phys_p-1:0] wakeup_one_hot;

      bsg_decode_with_v #(.num_out_p(phys_p)) wakeup_decode
        (.i(wakeup_tag[k].idx)
         ,.v_i(wakeup_v[k])
         ,.o(wakeup_one_hot)
         );

      bsg_dff_reset_set_clear #(.width_p(phys_p)) pending
        (.clk_i(clk_i)
         ,.reset_i(reset_i)
         ,.set_i(new_one_hot & {phys_p{insert}})
         ,.clear_i(wakeup_one_hot)
         ,.data_o(pending_r[k])
         );

      // the reorder FIFO: the operations of the unit in program order, and
      // whether each is done. old_mem holds what to free at retirement.
      logic [rob_width_lp-1:0] rob_id, head_id, done_id;
      logic                    free_v;
      logic [idx_width_lp-1:0] free_idx;

      bsg_fifo_reorder #(.width_p(1)
                         ,.els_p(window_p)
                         ) reorder
        (.clk_i(clk_i)
         ,.reset_i(reset_i)

         ,.fifo_alloc_v_o()
         ,.fifo_alloc_id_o(rob_id)
         ,.fifo_alloc_yumi_i(insert)

         ,.write_v_i(w_v_o[k])
         ,.write_id_i(done_id)
         ,.write_data_i(1'b0)

         ,.fifo_deq_v_o(head_done[k])
         ,.fifo_deq_data_o()
         ,.fifo_deq_id_o(head_id)
         ,.fifo_deq_yumi_i(retire_v_o[k])

         ,.empty_o()
         );

      bsg_mem_1r1w #(.width_p(1+idx_width_lp)
                     ,.els_p(window_p)
                     ) old_mem
        (.w_clk_i(clk_i)
         ,.w_reset_i(reset_i)

         ,.w_v_i(insert)
         ,.w_addr_i(rob_id)
         ,.w_data_i({mapped_r[k][dst_i[k]], old_idx})

         ,.r_v_i(retire_v_o[k])
         ,.r_addr_i(head_id)
         ,.r_data_o({free_v, free_idx})
         );

      bsg_decode_with_v #(.num_out_p(phys_p)) free_decode
        (.i(free_idx)
         ,.v_i(retire_v_o[k] & free_v)
         ,.o(free_one_hot)
         );

      // the sources: the tag of each, and whether it waits. the pending bits
      // are the state before this cycle's wakeups; the scheduler applies
      // those.
      tag_s [srcs_p-1:0] src_tag;
      logic [srcs_p-1:0] src_wait;

      for (genvar s = 0; s < srcs_p; s++)
        begin : look
          wire [part_width_lp-1:0] part = src_part_i[k][s];

          assign src_tag[s].part = part;
          assign src_tag[s].idx  = map_src[part][k][s];

          assign src_wait[s] = src_v_i[k][s] & pending_r[part][src_tag[s].idx];
        end

      logic [els_p-1:0]             alloc_one_hot, sel_one_hot;
      logic [srcs_p-1:0][ops_p-1:0] sel_bypass;
      tag_s [srcs_p-1:0]            sel_src;

      bsg_scheduler_dataflow #(.els_p(els_p)
                               ,.src_tags_p(srcs_p)
                               ,.wakeup_tags_p(ops_p)
                               ,.tag_width_p($bits(tag_s))
                               ) sched
        (.clk_i(clk_i)
         ,.reset_i(reset_i)

         ,.insert_v_i(insert)
         ,.insert_src_tags_v_i(src_wait)
         ,.insert_src_tags_i(src_tag)
         ,.insert_src_yumi_o()
         ,.insert_allocated_id_one_hot_o(alloc_one_hot)

         ,.wakeup_tags_v_i(wakeup_v)
         ,.wakeup_tags_i(wakeup_tag)

         ,.selected_operation_one_hot_o(sel_one_hot)
         ,.selected_operation_v_o(sel_v[k])
         ,.selected_bypass_o(sel_bypass)
         ,.selected_src_tags_o(sel_src)
         );

      assign room[k] = |alloc_one_hot;

      op_s op_li;

      assign op_li.rob_id = rob_id;
      assign op_li.dst    = new_idx;
      assign op_li.src_v  = src_v_i[k];
      assign op_li.imm    = imm_i[k];

      bsg_mem_1r1w_one_hot #(.width_p($bits(op_s))
                             ,.els_p(els_p)
                             ) payload
        (.w_clk_i(clk_i)
         ,.w_reset_i(reset_i)
         ,.w_v_i(alloc_one_hot & {els_p{insert}})
         ,.w_data_i(op_li)
         ,.r_v_i(sel_one_hot)
         ,.r_data_o(sel[k])
         );

      // one cycle after its selection, the operation reads its sources
      op_s                          rd_r;
      tag_s [srcs_p-1:0]            rd_src_r;
      logic [srcs_p-1:0][ops_p-1:0] rd_bypass_r;

      bsg_dff #(.width_p($bits(op_s)+srcs_p*($bits(tag_s)+ops_p))) rd_reg
        (.clk_i(clk_i)
         ,.data_i({sel[k], sel_src, sel_bypass})
         ,.data_o({rd_r, rd_src_r, rd_bypass_r})
         );

      // v_d[i] and id_d[i]: the operation selected i cycles ago, and its
      // place in the reorder FIFO and physical register
      logic [latency_lp:0]                                  v_r;
      logic [latency_lp-1:0][rob_width_lp+idx_width_lp-1:0] id_r;

      wire [latency_lp+1:0] v_d = {v_r, sel_v[k]};
      wire [latency_lp+1:0][rob_width_lp+idx_width_lp-1:0] id_d
        = {id_r, {rd_r.rob_id, rd_r.dst}, {sel[k].rob_id, sel[k].dst}};

      bsg_dff_reset #(.width_p(latency_lp+1)) v_reg
        (.clk_i(clk_i)
         ,.reset_i(reset_i)
         ,.data_i(v_d[latency_lp:0])
         ,.data_o(v_r)
         );

      bsg_dff #(.width_p(latency_lp*(rob_width_lp+idx_width_lp))) id_reg
        (.clk_i(clk_i)
         ,.data_i(id_d[latency_lp:1])
         ,.data_o(id_r)
         );

      assign wakeup_v[k]        = v_d[latency_lp-1];
      assign wakeup_tag[k].part = part_width_lp'(k);
      assign wakeup_tag[k].idx  = id_d[latency_lp-1][idx_width_lp-1:0];

      logic [srcs_p-1:0][width_p-1:0] src_data;

      for (genvar s = 0; s < srcs_p; s++)
        begin : src
          wire                bypass = |rd_bypass_r[s];
          logic [width_p-1:0] bypass_data;

          bsg_mux_one_hot #(.width_p(width_p)
                            ,.els_p(ops_p)
                            ) bypass_mux
            (.data_i(w_data_o)
             ,.sel_one_hot_i(rd_bypass_r[s])
             ,.data_o(bypass_data)
             );

          assign rd_v[k][s]   = v_d[1] & rd_r.src_v[s] & ~bypass;
          assign rd_tag[k][s] = rd_src_r[s];

          assign src_data[s] = ~rd_r.src_v[s] ? '0
                               : (bypass ? bypass_data : bank_r_data[rd_src_r[s].part][k][s]);
        end

      // the functional unit
      logic [width_p-1:0] result;

      always_comb
        begin
          result = rd_r.imm;

          for (integer s = 0; s < srcs_p; s++)
            result = result + (src_data[s] << s);
        end

      bsg_dff_chain #(.width_p(width_p)
                      ,.num_stages_p(latency_lp)
                      ) stages
        (.clk_i(clk_i)
         ,.data_i(result)
         ,.data_o(w_data_o[k])
         );

      // the bank checks its inputs from the first clock edge on
      assign w_v_o[k]   = v_d[latency_lp+1] & ~reset_i;
      assign w_idx_o[k] = w_v_o[k] ? id_d[latency_lp+1][idx_width_lp-1:0] : '0;
      assign done_id    = id_d[latency_lp+1][idx_width_lp+:rob_width_lp];

      // the bank: one write port, and a read port for every source of every
      // unit. its own checks fail the test if a register is read in the
      // cycle it is written.
      logic [ops_p-1:0][srcs_p-1:0]                   r_v;
      logic [ops_p-1:0][srcs_p-1:0][idx_width_lp-1:0] r_idx;

      for (genvar j = 0; j < ops_p; j++)
        begin : ru
          for (genvar s = 0; s < srcs_p; s++)
            begin : rs
              assign r_v[j][s]   = rd_v[j][s] & (rd_tag[j][s].part == part_width_lp'(k));
              assign r_idx[j][s] = rd_tag[j][s].idx;
            end
        end

      bsg_mem_multiport #(.width_p(width_p)
                          ,.els_p(phys_p)
                          ,.read_ports_p(ops_p*srcs_p)
                          ,.write_ports_p(1)
                          ) bank
        (.w_clk_i(clk_i)
         ,.w_reset_i(reset_i)

         ,.w_v_i(w_v_o[k])
         ,.w_addr_i(w_idx_o[k])
         ,.w_data_i(w_data_o[k])

         ,.r_v_i(r_v)
         ,.r_addr_i(r_idx)
         ,.r_data_o(bank_r_data[k])
         );
    end

endmodule
