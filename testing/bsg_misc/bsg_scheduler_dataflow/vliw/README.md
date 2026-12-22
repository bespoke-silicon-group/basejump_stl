`vliw_machine.sv` is a small dynamically scheduled machine built around
`bsg_scheduler_dataflow`, to use the scheduler the way a processor would.
`test_bsg.sv` runs programs on it. It checks the values against a model that
executes one instruction at a time, and checks that every operation starts as
soon as its sources are there, in whatever order the program has them.

## The machine

An instruction has `ops_p` operations, one for each functional unit. Unit k
takes `latency_p[k]` cycles and can start an operation every cycle. An
operation computes `dst = imm + src[0] + 2*src[1] + ...` from up to `srcs_p`
registers. The registers are in `ops_p` partitions of `regs_p` registers:
operation k writes a register of partition k, and reads registers of any
partition. All the operations of an instruction read the registers as they
were before the instruction. There are no branches.

The registers are renamed. Because only unit k writes partition k, everything
a write needs is per unit and has one port:

| Per unit | Module |
| --- | --- |
| Bank of `phys_p` physical registers | `bsg_mem_multiport`, one write port |
| Map from the registers of the partition to physical registers | `bsg_mem_multiport`, one write port |
| Free list | `bsg_id_pool_dealloc_alloc_one_hot` |
| Pending bit for each physical register, the wait bit of an inserted source | `bsg_dff_reset_set_clear` |
| Reorder FIFO, and the register to free at retirement | `bsg_fifo_reorder`, `bsg_mem_1r1w` |
| Scheduler of `els_p` entries, which also keeps the source tags, and the rest of the payload | `bsg_scheduler_dataflow`, `bsg_mem_1r1w_one_hot` |

A tag is a unit and a physical register of its bank. What crosses the units:

- **Reads.** A source may name any partition, so every map and every bank has
  a read port for each source of each unit.
- **Wakeup.** Every scheduler listens to the wakeup tags of all the units.
- **Bypass.** A unit can take a value from the output of any unit.
- **Retirement.** One FIFO (`bsg_fifo_1r1w_small_unhardened`) records which
  units each instruction in flight uses, up to `window_p` instructions. The
  oldest instruction retires when the oldest operation of each of those units
  is done. The units cannot retire on their own: an operation of another
  unit, from an older instruction, may still have to read the register that
  a retirement frees.

An operation of unit k does this, with L = `latency_p[k]`:

| Cycle | |
| --- | --- |
| insert | Its sources are looked up in the maps. Its destination gets a free physical register, and it gets a place in the reorder FIFO. |
| t | Scheduler k selects it and returns its source tags; the payload memory returns the rest. |
| t+1 | It reads its sources and enters the unit. |
| t+L-1 | Its destination tag goes out on wakeup port k of every scheduler. |
| t+L+1 | Its result is at the output of the unit and is written to the bank, where it can be read from t+L+2 on. The reorder FIFO records that it is done. |
| retire | Once its instruction is the oldest and all of it is done. The physical register that held the old value of its destination is freed. |

An operation that the tag wakes up is selected in t+L at the earliest, and
then reads in t+L+1, one cycle before the bank has the value. That is the
case `selected_bypass_o` reports, and the operation takes the value from the
output of the unit instead. So an operation enters its unit as the result it
needs leaves the unit that computes it.

## The test

`vliw_tester` makes up a program as it goes, and checks that:

- every write to a bank has the value of the model;
- every operation starts as soon as it can. With L the latency of its unit,
  a result cannot be written earlier than L cycles after the last of its
  sources is written, nor earlier than L+2 cycles after its instruction
  entered. The result must be written in the first cycle that allows, unless
  the unit wrote other results in every cycle from then on. So no unit is
  idle while its scheduler holds an operation that has its sources;
- the instructions retire whole and in program order, each operation with
  its value in its physical register;
- the registers, read through the maps, end with the values of the model,
  and no physical register is left in use without a register to hold;
- the machine never stops.

The second check is the one for the scheduling. A scheduler that selected its
operations in the order they were inserted would compute every value right;
it would only be slower, and fail this check.

The programs are of four kinds:

| `chain_p` | Program |
| --- | --- |
| 0 | Random instructions. An operation waits for results of any units, and the operations start in the order their sources come, not in the order of the program. |
| 1 | A chain: one operation per instruction, in a random unit, reading the result of the operation before it. |
| 2 | A chain of whole instructions: an operation in every unit, all reading one result of the instruction before. |
| 3 | Forks and joins. A fork has an operation in every unit, all reading the result of the join before it. A join is one operation that reads the results of `srcs_p` operations of the fork, in different units. |

In kinds 1 to 3 only one operation of a unit is ready at a time, so each
result must be written exactly L cycles after the last of its sources: the
operations run back to back. A join starts when the slowest of its sources
arrives; it takes that one from the bypass and the earlier ones from the
banks.

The modules check themselves too: `bsg_mem_multiport` that no register is
read in the cycle it is written, `bsg_id_pool_dealloc_alloc_one_hot` that only
registers in use are freed, and `bsg_fifo_reorder` that only done operations
retire. A missing bypass, for example, shows up in the first of these.

`test_bsg` runs 16 machines at once, 5,000 instructions each and each with
its own seed: eight with random programs, five with chains and three with
forks and joins, with 1 to 6 units of latency 1 to 8, 1 to 32 registers per
partition, 1 to 16 scheduler entries, windows of 2 to 32 instructions and 1
to 3 sources. One has a single spare physical register per bank, one has
schedulers of one entry, and one has a window of two instructions; each of
these must have made instructions wait for what it is short of. Two of the
random machines must have started operations before older ones of their
unit, and behind other ready ones, and a random machine and a machine of
forks and joins must have waited for sources that came in different cycles.

Run from this directory with the selected simulator on `PATH`:

```sh
make SIMULATOR=vcs check
make SIMULATOR=verilator check
```

Failures call `$fatal` or fail an assertion, and a successful run must print
the `[BSG_FINISH]` marker and no error line. A failed assertion does not stop
VCS, so the check also looks for error lines.

## Limits

- A scheduler with one entry holds an operation for a cycle and can reuse the
  entry only in the cycle after, so the chains and the forks and joins need
  `els_p` of 2 or more to run back to back. They also need a window of the
  longest latency plus 4 instructions, and that many spare physical registers
  (`phys_p` - `regs_p`). Instructions may still wait to enter; back to back
  means that an operation is in its scheduler before the tag of its last
  source goes out.
- The scheduler selects the ready operation in the lowest entry, not the
  oldest. The test does not care which ready operation a unit starts, only
  that it starts one; it reports how long a ready operation waited.
