The test compares `bsg_scheduler_dataflow` with a reference model of its
entries. For each entry, the model records whether it holds an operation,
which of that operation's source tags have not yet been woken up, and which
wakeup port woke up each source in the previous cycle. Each cycle, the test
checks that:

- an insertion is accepted (`insert_src_yumi_o`) exactly when an entry is
  free;
- `insert_allocated_id_one_hot_o` offers a single free entry;
- `selected_operation_v_o` is 1 exactly when some entry is ready, and
  `selected_operation_one_hot_o` selects at most one entry, which is ready;
- `selected_bypass_o` names, for each source of the selected operation, the
  wakeup port that woke it up in the previous cycle, and is zero when no
  operation is selected or the wakeup was earlier than that;
- `selected_src_tags_o` returns the source tags the selected operation was
  inserted with, and is zero when no operation is selected.

A wakeup in the cycle of an insertion applies to the inserted operation. A
tag is on at most one wakeup port in a cycle; the scheduler asserts that.

It runs three configurations at once (`els_p` = 4, 3 and 5, with different
numbers of source and wakeup tags), each for 1,000 cycles of random stimulus
with a reset halfway through. The test makes its own random numbers, so every
simulator runs the same cycles. Each configuration must also see accepted and
rejected insertions, a wakeup in the cycle of an insertion and one of a
waiting source, a bypass after each, and a selection later than the cycle
after the wakeup.

Run from this directory with the selected simulator on `PATH`:

```sh
make SIMULATOR=vcs check
make SIMULATOR=verilator check
```

Failures call `$fatal`, and a successful run must print the `[BSG_FINISH]`
marker and no error line. `VCS_FLAGS` and `VERILATOR_FLAGS` accept additional
build options.

`vliw/` has a second test: a small machine built around the scheduler, with
renamed registers, functional units of several latencies, and bypasses.
