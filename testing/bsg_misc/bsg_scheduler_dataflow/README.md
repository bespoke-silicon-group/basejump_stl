The test compares `bsg_scheduler_dataflow` with a reference model of its
entries. For each entry, the model records whether it holds an operation and
which of that operation's source tags have not yet been woken up. Each cycle,
the test checks that:

- an insertion is accepted (`insert_src_yumi_o`) exactly when an entry is
  free;
- `insert_allocated_id_one_hot_o` offers a single free entry;
- `selected_operation_v_o` is 1 exactly when some entry is ready, and
  `selected_operation_one_hot_o` selects at most one entry, which is ready.

It runs three configurations at once (`els_p` = 4, 3 and 5, with different
numbers of source and wakeup tags), each for 1,000 cycles of deterministic
random stimulus with a reset halfway through. Each configuration must also
see accepted and rejected insertions, selections, and wakeups.

The stimulus never wakes up a tag in the cycle in which an inserted operation
starts waiting for it, and the test does not check `selected_bypass_o`.

Run from this directory with the selected simulator on `PATH`:

```sh
make SIMULATOR=vcs check
make SIMULATOR=verilator check
```

Failures call `$fatal`, and a successful run must print the `[BSG_FINISH]`
marker. `VCS_FLAGS` and `VERILATOR_FLAGS` accept additional build options.
The module's debug `$display`s print a line per entry and one for the
scheduler every cycle.
