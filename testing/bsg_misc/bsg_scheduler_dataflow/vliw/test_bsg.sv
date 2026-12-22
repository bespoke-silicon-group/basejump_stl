// Runs programs on vliw_machine. Checks the values against a model that
// executes one instruction at a time, and the cycle in which each operation
// starts against the cycle in which its sources are there.
//
// vliw_tester makes up the program as it goes:
//
//   chain_p = 0   random instructions
//   chain_p = 1   a chain: an instruction has one operation, in a random
//                 unit, that reads the result of the operation before it
//   chain_p = 2   a chain of whole instructions: an operation in every unit,
//                 all reading the result of one operation, in a random unit,
//                 of the instruction before it
//   chain_p = 3   forks and joins. A fork is an instruction with an
//                 operation in every unit, all reading the result of the
//                 join before it. A join is one operation, in a random unit,
//                 that reads the results of srcs_p operations of the fork
//                 before it, in different units, so they come at different
//                 times if the units differ.
//
// When an operation can start. Let L be the latency of its unit. Its result
// cannot be written earlier than L cycles after the last of its sources is
// written (it takes that source from the bypass), nor earlier than L+2
// cycles after its instruction entered. For every operation of every
// program, the test checks that the result is written in the first cycle
// that allows, unless the unit wrote other results in every cycle from then
// on: other operations were ready too, and a unit starts one a cycle. So no
// unit is idle while an operation in its scheduler has its sources, in
// whatever order the program has them.
//
// In the programs with chain_p != 0 only one operation of a unit is ready at
// a time, so every result must be written exactly L cycles after the last of
// its sources, which is what running back to back means. For that, an
// operation must be in its scheduler before the tag of its last source goes
// out; the instructions may wait to enter as long as that holds. It needs a
// scheduler of two entries or more, and a window and spare physical
// registers that outlast the slowest unit: window_p and phys_p - regs_p of
// the longest latency plus 4 or more.

`include "bsg_defines.sv"

module vliw_tester
  #(parameter `BSG_INV_PARAM(ops_p)
    , parameter `BSG_INV_PARAM(regs_p)
    , parameter `BSG_INV_PARAM(phys_p)
    , parameter `BSG_INV_PARAM(els_p)
    , parameter `BSG_INV_PARAM(window_p)
    , parameter [ops_p-1:0][31:0] `BSG_INV_PARAM(latency_p)
    , parameter srcs_p = 2
    , parameter width_p = 16
    , parameter chain_p = 0
    , parameter instructions_p = 5000
    , parameter seed_p = 1
    , localparam part_width_lp = `BSG_SAFE_CLOG2(ops_p)
    , localparam reg_width_lp  = `BSG_SAFE_CLOG2(regs_p)
    , localparam idx_width_lp  = `BSG_SAFE_CLOG2(phys_p)
    )
   (input clk_i
    , input reset_i
    , output bit done_o
    , output int errors_o
    , output int operations_o
    );

  // the instruction offered to the machine
  bit                                            v;
  bit [ops_p-1:0]                                op_v;
  bit [ops_p-1:0][reg_width_lp-1:0]              dst;
  bit [ops_p-1:0][srcs_p-1:0]                    src_v;
  bit [ops_p-1:0][srcs_p-1:0][part_width_lp-1:0] src_part;
  bit [ops_p-1:0][srcs_p-1:0][reg_width_lp-1:0]  src;
  bit [ops_p-1:0][width_p-1:0]                   imm;

  wire                                yumi;
  wire [ops_p-1:0]                    w_v;
  wire [ops_p-1:0][idx_width_lp-1:0]  w_idx;
  wire [ops_p-1:0][width_p-1:0]       w_data;
  wire [ops_p-1:0]                    retire_v;

  vliw_machine #(.ops_p(ops_p)
                 ,.regs_p(regs_p)
                 ,.phys_p(phys_p)
                 ,.width_p(width_p)
                 ,.els_p(els_p)
                 ,.window_p(window_p)
                 ,.latency_p(latency_p)
                 ,.srcs_p(srcs_p)
                 ) machine
    (.clk_i(clk_i)
     ,.reset_i(reset_i)
     ,.v_i(v)
     ,.op_v_i(op_v)
     ,.dst_i(dst)
     ,.src_v_i(src_v)
     ,.src_part_i(src_part)
     ,.src_i(src)
     ,.imm_i(imm)
     ,.yumi_o(yumi)
     ,.w_v_o(w_v)
     ,.w_idx_o(w_idx)
     ,.w_data_o(w_data)
     ,.retire_v_o(retire_v)
     );

  // the model: the registers after the instructions accepted so far
  bit [width_p-1:0]           model [ops_p][regs_p];
  bit [ops_p-1:0][regs_p-1:0] has_value;

  // the operations in flight, by the physical register they are to write:
  // the value, the physical registers of the sources, the cycle in which it
  // entered, and its place in the order of its unit
  bit               exp_v     [ops_p][phys_p];
  bit [width_p-1:0] exp_value [ops_p][phys_p];
  bit [srcs_p-1:0]  exp_src_v [ops_p][phys_p];
  int               exp_src_p [ops_p][phys_p][srcs_p];
  int               exp_src_i [ops_p][phys_p][srcs_p];
  int               exp_at    [ops_p][phys_p];
  int               exp_seq   [ops_p][phys_p];

  int phys_of    [ops_p][regs_p];  // the physical register that has each register
  int written_at [ops_p][phys_p];  // cycle of the last write
  int streak     [ops_p];          // cycles in a row, up to the one before this, in which the unit wrote
  int inserted   [ops_p];          // operations of the unit so far

  // the operations of each unit that have not retired, in program order,
  // and the instructions in flight
  bit [idx_width_lp-1:0] ord_idx   [ops_p][window_p];
  bit [width_p-1:0]      ord_value [ops_p][window_p];
  int                    ord_head [ops_p], ord_count [ops_p];
  bit [ops_p-1:0]        inst_ops [window_p];
  int                    inst_head, inst_count;

  // what the test reads inside the machine
  wire [ops_p-1:0][idx_width_lp-1:0]             new_idx;      // the physical register an operation gets
  wire [ops_p-1:0][width_p-1:0]                  head_value;   // what the bank holds for the oldest operation
  wire [ops_p-1:0][regs_p-1:0][width_p-1:0]      final_value;  // the registers, through the map
  wire [ops_p-1:0][31:0]                         allocated;    // physical registers in use

  for (genvar k = 0; k < ops_p; k++)
    begin : tap
      assign new_idx[k]    = machine.unit[k].new_idx;
      assign head_value[k] = machine.unit[k].bank.mem[ord_idx[k][ord_head[k]]];
      assign allocated[k]  = $countones(machine.unit[k].free_list.allocated_r);

      for (genvar r = 0; r < regs_p; r++)
        begin : fin
          assign final_value[k][r] = machine.unit[k].bank.mem[machine.unit[k].map.mem[r]];
        end
    end

  int unsigned rnd_r = (seed_p == 0) ? 32'd1 : seed_p;

  // a random number below n; the same in every simulator
  function automatic int unsigned rnd(int unsigned n);
    rnd_r ^= rnd_r << 13;
    rnd_r ^= rnd_r >> 17;
    rnd_r ^= rnd_r << 5;
    return (rnd_r >> 4) % n;
  endfunction

  int                               accepted;   // instructions
  bit [ops_p-1:0]                   last_v;     // the units of the last instruction
  bit [ops_p-1:0][reg_width_lp-1:0] last_dst;   // and what they write
  int                               link_part, link_reg;  // chains: the register the next instruction reads

  // the next instruction
  bit [ops_p-1:0]                                op_v_n;
  bit [ops_p-1:0][reg_width_lp-1:0]              dst_n;
  bit [ops_p-1:0][srcs_p-1:0]                    src_v_n;
  bit [ops_p-1:0][srcs_p-1:0][part_width_lp-1:0] src_part_n;
  bit [ops_p-1:0][srcs_p-1:0][reg_width_lp-1:0]  src_n;
  bit [ops_p-1:0][width_p-1:0]                   imm_n;

  // make it up
  function automatic void next_instruction();
    int k, p, r, n;

    op_v_n  = '0;
    src_v_n = '0;

    if (chain_p == 3 && accepted % 2 == 1)
      begin
        // a join: its sources are the results of the fork in srcs_p units,
        // different ones if there are that many
        k = rnd(ops_p);
        p = rnd(ops_p);
        op_v_n[k] = 1'b1;
        dst_n[k]  = reg_width_lp'(accepted % regs_p);
        imm_n[k]  = width_p'(rnd(1 << 16));
        for (int s = 0; s < srcs_p; s++)
          begin
            src_v_n[k][s]    = 1'b1;
            src_part_n[k][s] = part_width_lp'((p + s) % ops_p);
            src_n[k][s]      = reg_width_lp'(link_reg);
          end
        link_part = k;
        link_reg  = accepted % regs_p;
      end
    else if (chain_p != 0)
      begin
        k = rnd(ops_p);
        for (int j = 0; j < ops_p; j++)
          if (chain_p != 1 || j == k)
            begin
              op_v_n[j] = 1'b1;
              dst_n[j]  = reg_width_lp'(accepted % regs_p);
              imm_n[j]  = width_p'(rnd(1 << 16));
              for (int s = 0; s < srcs_p; s++)
                begin
                  src_v_n[j][s]    = (accepted > 0) && (s == 0 || rnd(2) == 1);
                  src_part_n[j][s] = part_width_lp'(link_part);
                  src_n[j][s]      = reg_width_lp'(link_reg);
                end
            end
        link_part = k;
        link_reg  = accepted % regs_p;
      end
    else
      for (k = 0; k < ops_p; k++)
        if (rnd(4) != 0)
          begin
            op_v_n[k] = 1'b1;
            dst_n[k]  = reg_width_lp'(rnd(regs_p));
            imm_n[k]  = width_p'(rnd(1 << 16));

            // a source is any register that has a value; half the time,
            // one that the last instruction writes
            for (int s = 0; s < srcs_p; s++)
              if (rnd(4) != 0 && has_value != '0)
                begin
                  if (rnd(2) == 1 && last_v != '0)
                    begin
                      p = rnd(ops_p);
                      while (!last_v[p])
                        p = (p + 1) % ops_p;
                      r = int'(last_dst[p]);
                    end
                  else
                    begin
                      n = rnd(ops_p * regs_p);
                      while (!has_value[n / regs_p][n % regs_p])
                        n = (n + 1) % (ops_p * regs_p);
                      p = n / regs_p;
                      r = n % regs_p;
                    end
                  src_v_n[k][s]    = 1'b1;
                  src_part_n[k][s] = part_width_lp'(p);
                  src_n[k][s]      = reg_width_lp'(r);
                end
          end

    last_v   = op_v_n;
    last_dst = dst_n;
  endfunction

  function automatic void error(string message);
    errors_o++;
    if (errors_o <= 10)
      $display("[BSG_ERROR] %m at time %0t: %s", $time, message);
  endfunction

  int cycle, in_flight, idle;
  int stalled_full, stalled_regs, stalled_window;
  bit finishing;
  bit [width_p-1:0] value [ops_p];
  int src_phys [ops_p][srcs_p];
  int i;

  // how the operations started: back to back after the last of their
  // sources; in the cycle after they entered, with nothing to wait for;
  // later, behind other ready operations of their unit. and how many started
  // before an older operation of their unit, and how many waited for sources
  // that were written in different cycles.
  int followed, at_once, unit_busy, overtook, joins;

  // Unit k writes physical register d in this cycle: check when that
  // operation started.
  function automatic void check_start(int k, int d);
    int lat   = int'(latency_p[k]);
    int enter = exp_at[k][d] + lat + 2;  // the first cycle its insertion allows
    int need  = 0;                       // the first cycle its sources allow
    int first, sp, si, w;
    int waited_for = 0, waited_w = 0;
    bit joined = 1'b0, older = 1'b0;

    for (int s = 0; s < srcs_p; s++)
      if (exp_src_v[k][d][s])
        begin
          sp = exp_src_p[k][d][s];
          si = exp_src_i[k][d][s];
          w  = written_at[sp][si];
          if (exp_v[sp][si])
            error($sformatf("unit %0d writes before source %0d of its operation is written", k, s));
          if (w + lat > need)
            need = w + lat;

          // a source it waited for in its scheduler: the tag went out in the
          // cycle in which it entered, or later
          if (w >= exp_at[k][d] + 2)
            begin
              if (waited_for != 0 && w != waited_w)
                joined = 1'b1;
              waited_w = w;
              waited_for++;
            end
        end

    first = (need > enter) ? need : enter;

    if (cycle < first)
      error($sformatf("unit %0d writes %0d cycles before its sources and its insertion allow", k, first - cycle));
    else if (cycle - first > streak[k])
      error($sformatf("unit %0d writes %0d cycles after its operation could have, and was idle meanwhile"
                      , k, cycle - first));

    // nothing competes in a chain, or among forks and joins
    if (chain_p != 0 && exp_src_v[k][d] != '0)
      begin
        if (need < enter)
          error($sformatf("unit %0d writes, but its operation entered after the tag of its last source went out", k));
        else if (cycle != need)
          error($sformatf("unit %0d writes %0d cycles after the last of its sources was written, expected %0d"
                          , k, cycle - need + lat, lat));
      end

    for (int j = 0; j < phys_p; j++)
      if (exp_v[k][j] && exp_seq[k][j] < exp_seq[k][d])
        older = 1'b1;

    if (cycle != first)      unit_busy++;
    else if (need >= enter)  followed++;
    else                     at_once++;
    if (older)               overtook++;
    if (joined)              joins++;
  endfunction

  always @(posedge clk_i)
    if (reset_i)
      begin
        v <= 1'b0;
      end
    else if (!done_o)
      begin
        cycle++;
        idle++;

        // the writes to the banks
        for (int k = 0; k < ops_p; k++)
          if (w_v[k])
            begin
              idle = 0;
              i = int'(w_idx[k]);
              if (!exp_v[k][i])
                error($sformatf("unit %0d writes %x to physical register %0d, which no operation is to write"
                                , k, w_data[k], i));
              else
                begin
                  if (w_data[k] !== exp_value[k][i])
                    error($sformatf("unit %0d writes %x to physical register %0d, expected %x"
                                    , k, w_data[k], i, exp_value[k][i]));

                  check_start(k, i);
                  exp_v[k][i] = 1'b0;
                end
            end

        for (int k = 0; k < ops_p; k++)
          begin
            if (w_v[k])
              written_at[k][w_idx[k]] = cycle;
            streak[k] = w_v[k] ? streak[k] + 1 : 0;
          end

        // retirement: the operations of the oldest instruction, all in the
        // same cycle, each with its value in its physical register
        if (machine.retire_inst)
          begin
            idle = 0;
            if (inst_count == 0)
              error("an instruction retires, but none is in flight");
            else
              begin
                if (retire_v !== inst_ops[inst_head])
                  error($sformatf("units %b retire, but the oldest instruction has units %b"
                                  , retire_v, inst_ops[inst_head]));
                inst_head = (inst_head + 1) % window_p;
                inst_count--;
              end
          end

        for (int k = 0; k < ops_p; k++)
          if (retire_v[k])
            begin
              if (ord_count[k] == 0)
                error($sformatf("unit %0d retires an operation, but it has none in flight", k));
              else
                begin
                  i = int'(ord_idx[k][ord_head[k]]);
                  if (exp_v[k][i])
                    error($sformatf("unit %0d retires an operation that has not written physical register %0d"
                                    , k, i));
                  else if (head_value[k] !== ord_value[k][ord_head[k]])
                    error($sformatf("unit %0d retires an operation with %x in physical register %0d, expected %x"
                                    , k, head_value[k], i, ord_value[k][ord_head[k]]));
                  ord_head[k] = (ord_head[k] + 1) % window_p;
                  ord_count[k]--;
                  in_flight--;
                end
            end

        // the model executes an instruction when the machine accepts it.
        // all its operations read the registers, and where they are, before
        // any of them writes.
        if (v & yumi)
          begin
            idle = 0;
            for (int k = 0; k < ops_p; k++)
              begin
                value[k] = imm[k];
                for (int s = 0; s < srcs_p; s++)
                  if (src_v[k][s])
                    begin
                      value[k] += model[src_part[k][s]][src[k][s]] << s;
                      src_phys[k][s] = phys_of[src_part[k][s]][src[k][s]];
                    end
              end
            for (int k = 0; k < ops_p; k++)
              if (op_v[k])
                begin
                  model[k][dst[k]] = value[k];
                  has_value[k][dst[k]] = 1'b1;

                  i = int'(new_idx[k]);
                  if (exp_v[k][i])
                    error($sformatf("unit %0d gives out physical register %0d, which an operation has yet to write"
                                    , k, i));
                  exp_v[k][i]     = 1'b1;
                  exp_value[k][i] = value[k];
                  exp_src_v[k][i] = src_v[k];
                  for (int s = 0; s < srcs_p; s++)
                    begin
                      exp_src_p[k][i][s] = int'(src_part[k][s]);
                      exp_src_i[k][i][s] = src_phys[k][s];
                    end
                  exp_at[k][i]    = cycle;
                  exp_seq[k][i]   = inserted[k];
                  inserted[k]++;
                  phys_of[k][dst[k]] = i;

                  if (ord_count[k] == window_p)
                    error($sformatf("unit %0d has more than %0d operations in flight", k, window_p));
                  else
                    begin
                      ord_idx[k][(ord_head[k] + ord_count[k]) % window_p]   = idx_width_lp'(i);
                      ord_value[k][(ord_head[k] + ord_count[k]) % window_p] = value[k];
                      ord_count[k]++;
                    end
                  in_flight++;
                  operations_o++;
                end

            if (inst_count == window_p)
              error($sformatf("more than %0d instructions in flight", window_p));
            else
              begin
                inst_ops[(inst_head + inst_count) % window_p] = op_v;
                inst_count++;
              end
            accepted++;
          end
        else if (v)
          begin
            if (!machine.order_ready)                     stalled_window++;
            else if ((op_v & ~machine.reg_avail) != '0)  stalled_regs++;
            else                                          stalled_full++;
          end

        if (!v || yumi)
          begin
            if (accepted < instructions_p)
              next_instruction();
            v        <= (accepted < instructions_p);
            op_v     <= op_v_n;
            dst      <= dst_n;
            src_v    <= src_v_n;
            src_part <= src_part_n;
            src      <= src_n;
            imm      <= imm_n;
          end

        if (idle == 1000)
          error("nothing has happened for 1000 cycles");

        if (finishing)
          finish();
        else if ((accepted == instructions_p && in_flight == 0 && inst_count == 0) || idle == 1000)
          finishing = 1'b1;
      end

  // how the sources were read, how many of them were woken up in the cycle
  // in which their operation was inserted, how full the schedulers got, and
  // how long an operation that was ready waited to be selected
  int from_bypass [ops_p][srcs_p], from_bank [ops_p][srcs_p], woken_at_insert [ops_p][srcs_p];
  int waiting [ops_p], most_waiting [ops_p];
  int ready_for [ops_p][els_p], longest_ready [ops_p];

  for (genvar k = 0; k < ops_p; k++)
    begin : stat
      always @(posedge clk_i)
        if (!reset_i)
          begin
            waiting[k] += int'(machine.unit[k].insert) - int'(machine.sel_v[k]);
            if (waiting[k] > most_waiting[k])
              most_waiting[k] = waiting[k];

            for (int e = 0; e < els_p; e++)
              if (machine.unit[k].sched.ready_to_issue[e] & ~machine.unit[k].sel_one_hot[e])
                begin
                  ready_for[k][e]++;
                  if (ready_for[k][e] > longest_ready[k])
                    longest_ready[k] = ready_for[k][e];
                end
              else
                ready_for[k][e] = 0;
          end

      for (genvar s = 0; s < srcs_p; s++)
        begin : source
          // the tag this source waits for is on a wakeup port
          logic woken;

          always_comb
            begin
              woken = 1'b0;
              for (int j = 0; j < ops_p; j++)
                woken |= machine.wakeup_v[j] && machine.wakeup_tag[j] == machine.unit[k].src_tag[s];
            end

          always @(posedge clk_i)
            if (!reset_i)
              begin
                if (machine.unit[k].v_d[1] & machine.unit[k].rd_r.src_v[s])
                  begin
                    if (machine.unit[k].src[s].bypass) from_bypass[k][s]++;
                    else                               from_bank[k][s]++;

                    if (!$onehot0(machine.unit[k].rd_bypass_r[s]))
                      error($sformatf("unit %0d source %0d: selected_bypass_o was %b, not one-hot"
                                      , k, s, machine.unit[k].rd_bypass_r[s]));
                  end

                if (machine.unit[k].insert & machine.unit[k].src_wait[s] & woken)
                  woken_at_insert[k][s]++;
              end
        end
    end

  function automatic void finish();
    int bypassed = 0, bank = 0, at_insert = 0, fullest = 0, longest = 0;

    for (int k = 0; k < ops_p; k++)
      begin
        for (int r = 0; r < regs_p; r++)
          if (has_value[k][r] && final_value[k][r] !== model[k][r])
            error($sformatf("register %0d of partition %0d ends as %x, expected %x"
                            , r, k, final_value[k][r], model[k][r]));

        // every physical register in use must hold the value of a register
        if (allocated[k] != $countones(has_value[k]))
          error($sformatf("bank %0d ends with %0d physical registers in use, for %0d registers"
                          , k, allocated[k], $countones(has_value[k])));

        if (most_waiting[k] > fullest)
          fullest = most_waiting[k];
        if (longest_ready[k] > longest)
          longest = longest_ready[k];
        for (int s = 0; s < srcs_p; s++)
          begin
            bypassed  += from_bypass[k][s];
            bank      += from_bank[k][s];
            at_insert += woken_at_insert[k][s];
          end
      end

    // a random program must use every path; in a chain, every source is
    // bypassed (a join finds its earlier sources in the banks)
    if (bypassed == 0 || (chain_p == 0 && (bank == 0 || at_insert == 0)) || ((chain_p == 1 || chain_p == 2) && bank != 0))
      error($sformatf("weak stimulus: %0d sources bypassed, %0d from the banks, %0d woken at insertion"
                      , bypassed, bank, at_insert));

    $write("%m: ops_p=%0d regs_p=%0d phys_p=%0d els_p=%0d window_p=%0d srcs_p=%0d latency_p="
           , ops_p, regs_p, phys_p, els_p, window_p, srcs_p);
    for (int k = 0; k < ops_p; k++)
      begin
        $write("%0d", latency_p[k]);
        if (k != ops_p-1)
          $write(",");
      end
    $display(" chain_p=%0d: %0d instructions, %0d operations, %0d cycles", chain_p, accepted, operations_o, cycle);
    $display("    started: %0d back to back after their last source, %0d with nothing to wait for, %0d behind other operations of their unit"
             , followed, at_once, unit_busy);
    $display("    %0d started before an older operation of their unit; %0d waited for sources written in different cycles"
             , overtook, joins);
    $display("    sources: %0d bypassed (%0d woken up at insertion), %0d from the banks"
             , bypassed, at_insert, bank);
    $display("    stalled: %0d cycles for a scheduler entry, %0d for a physical register, %0d for the window"
             , stalled_full, stalled_regs, stalled_window);
    $display("    at most %0d operations in a scheduler; a ready operation waited at most %0d cycles to be selected"
             , fullest, longest);
    $display("    %0d errors", errors_o);

    done_o = 1'b1;
  endfunction

endmodule

module test_bsg;

  localparam tests_lp = 16;

  bit clk;
  bit reset = 1'b1;
  wire [tests_lp-1:0] done;
  int errors [tests_lp], operations [tests_lp];

  bsg_nonsynth_clock_gen #(.cycle_time_p(10)) clock_gen
    (.o(clk));

  initial
    begin
      repeat (16) @(negedge clk);
      reset = 1'b0;
    end

  // random programs
  vliw_tester #(.ops_p(1), .regs_p(4), .phys_p(8), .els_p(2), .window_p(4), .latency_p({32'd1}), .seed_p(1)) t0
    (.clk_i(clk), .reset_i(reset), .done_o(done[0]), .errors_o(errors[0]), .operations_o(operations[0]));

  vliw_tester #(.ops_p(2), .regs_p(8), .phys_p(16), .els_p(4), .window_p(8), .latency_p({32'd3, 32'd1}), .seed_p(2)) t1
    (.clk_i(clk), .reset_i(reset), .done_o(done[1]), .errors_o(errors[1]), .operations_o(operations[1]));

  vliw_tester #(.ops_p(4), .regs_p(8), .phys_p(24), .els_p(8), .window_p(16), .latency_p({32'd1, 32'd4, 32'd2, 32'd1}), .seed_p(3)) t2
    (.clk_i(clk), .reset_i(reset), .done_o(done[2]), .errors_o(errors[2]), .operations_o(operations[2]));

  vliw_tester #(.ops_p(3), .regs_p(5), .phys_p(9), .els_p(3), .window_p(5), .latency_p({32'd5, 32'd1, 32'd2}), .srcs_p(3), .seed_p(4)) t3
    (.clk_i(clk), .reset_i(reset), .done_o(done[3]), .errors_o(errors[3]), .operations_o(operations[3]));

  vliw_tester #(.ops_p(6), .regs_p(16), .phys_p(48), .els_p(16), .window_p(32), .latency_p({32'd8, 32'd1, 32'd3, 32'd1, 32'd2, 32'd1}), .srcs_p(1), .seed_p(5)) t4
    (.clk_i(clk), .reset_i(reset), .done_o(done[4]), .errors_o(errors[4]), .operations_o(operations[4]));

  // one spare physical register in each bank
  vliw_tester #(.ops_p(4), .regs_p(2), .phys_p(3), .els_p(2), .window_p(8), .latency_p({32'd2, 32'd1, 32'd1, 32'd3}), .seed_p(6)) t5
    (.clk_i(clk), .reset_i(reset), .done_o(done[5]), .errors_o(errors[5]), .operations_o(operations[5]));

  // schedulers of one entry
  vliw_tester #(.ops_p(3), .regs_p(32), .phys_p(64), .els_p(1), .window_p(16), .latency_p({32'd3, 32'd2, 32'd1}), .seed_p(7)) t6
    (.clk_i(clk), .reset_i(reset), .done_o(done[6]), .errors_o(errors[6]), .operations_o(operations[6]));

  // a window of two instructions
  vliw_tester #(.ops_p(4), .regs_p(16), .phys_p(40), .els_p(4), .window_p(2), .latency_p({32'd3, 32'd1, 32'd6, 32'd1}), .seed_p(8)) t7
    (.clk_i(clk), .reset_i(reset), .done_o(done[7]), .errors_o(errors[7]), .operations_o(operations[7]));

  // chains of single operations
  vliw_tester #(.ops_p(1), .regs_p(1), .phys_p(8), .els_p(2), .window_p(6), .latency_p({32'd1}), .chain_p(1), .seed_p(9)) t8
    (.clk_i(clk), .reset_i(reset), .done_o(done[8]), .errors_o(errors[8]), .operations_o(operations[8]));

  vliw_tester #(.ops_p(3), .regs_p(2), .phys_p(12), .els_p(2), .window_p(8), .latency_p({32'd3, 32'd2, 32'd1}), .chain_p(1), .seed_p(10)) t9
    (.clk_i(clk), .reset_i(reset), .done_o(done[9]), .errors_o(errors[9]), .operations_o(operations[9]));

  vliw_tester #(.ops_p(2), .regs_p(7), .phys_p(24), .els_p(5), .window_p(16), .latency_p({32'd1, 32'd4}), .srcs_p(3), .chain_p(1), .seed_p(11)) t10
    (.clk_i(clk), .reset_i(reset), .done_o(done[10]), .errors_o(errors[10]), .operations_o(operations[10]));

  // chains of whole instructions
  vliw_tester #(.ops_p(4), .regs_p(4), .phys_p(16), .els_p(2), .window_p(8), .latency_p({32'd1, 32'd1, 32'd1, 32'd1}), .chain_p(2), .seed_p(12)) t11
    (.clk_i(clk), .reset_i(reset), .done_o(done[11]), .errors_o(errors[11]), .operations_o(operations[11]));

  vliw_tester #(.ops_p(3), .regs_p(8), .phys_p(24), .els_p(2), .window_p(12), .latency_p({32'd5, 32'd3, 32'd1}), .srcs_p(3), .chain_p(2), .seed_p(13)) t12
    (.clk_i(clk), .reset_i(reset), .done_o(done[12]), .errors_o(errors[12]), .operations_o(operations[12]));

  // forks and joins
  vliw_tester #(.ops_p(3), .regs_p(4), .phys_p(12), .els_p(2), .window_p(8), .latency_p({32'd4, 32'd2, 32'd1}), .chain_p(3), .seed_p(14)) t13
    (.clk_i(clk), .reset_i(reset), .done_o(done[13]), .errors_o(errors[13]), .operations_o(operations[13]));

  vliw_tester #(.ops_p(4), .regs_p(2), .phys_p(8), .els_p(2), .window_p(6), .latency_p({32'd1, 32'd1, 32'd1, 32'd1}), .srcs_p(3), .chain_p(3), .seed_p(15)) t14
    (.clk_i(clk), .reset_i(reset), .done_o(done[14]), .errors_o(errors[14]), .operations_o(operations[14]));

  vliw_tester #(.ops_p(6), .regs_p(8), .phys_p(24), .els_p(4), .window_p(16), .latency_p({32'd8, 32'd1, 32'd3, 32'd1, 32'd2, 32'd1}), .srcs_p(3), .chain_p(3), .seed_p(16)) t15
    (.clk_i(clk), .reset_i(reset), .done_o(done[15]), .errors_o(errors[15]), .operations_o(operations[15]));

  initial
    begin
      int total_errors, total_operations;

      wait (&done);
      total_errors = 0;
      total_operations = 0;
      for (int i = 0; i < tests_lp; i++)
        begin
          total_errors += errors[i];
          total_operations += operations[i];
        end
      if (total_errors != 0)
        $fatal(1, "[BSG_ERROR] vliw_machine: %0d errors", total_errors);
      // the three special machines must have waited for what they are short of
      if (t5.stalled_regs == 0 || t6.stalled_full == 0 || t7.stalled_window == 0)
        $fatal(1, "[BSG_ERROR] vliw_machine: weak stimulus: %0d, %0d and %0d cycles stalled in t5, t6 and t7"
               , t5.stalled_regs, t6.stalled_full, t7.stalled_window);
      // two random machines must have started operations before older ones
      // of their unit, and behind other ready ones; a random machine and the
      // forks and joins must have waited for sources of different cycles
      if (t2.overtook == 0 || t4.overtook == 0 || t2.unit_busy == 0 || t4.unit_busy == 0
          || t2.joins == 0 || t13.joins == 0)
        $fatal(1, "[BSG_ERROR] vliw_machine: weak stimulus: %0d and %0d operations out of order and %0d and %0d behind others in t2 and t4, %0d and %0d joins in t2 and t13"
               , t2.overtook, t4.overtook, t2.unit_busy, t4.unit_busy, t2.joins, t13.joins);
      $display("[BSG_FINISH] vliw_machine: %0d machines, %0d operations, no errors"
               , tests_lp, total_operations);
      $finish;
    end

  initial
    begin
      #10000000;
      $fatal(1, "[BSG_ERROR] vliw_machine timeout");
    end

endmodule
