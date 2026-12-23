This regression checks that the two tag assertions in `bsg_cache.sv`
("Multiple cache hit detected" and "There should be at least one unlocked way
in a set") are checked only for requests that read the tag RAM.

`TAGST` and the uncached operations do not read the tag RAM. When one of them
reaches the tv stage, the tag RAM output (`latch_last_read_p=1`) still holds the
last read, or its power-up value if no tag has been read since reset. That is
the case for the whole `TAGST` sweep after reset. The tag RAM is not reset, so
a two-state or random-init simulator, or a formal tool, may start it with any
value.

The test sets the tag RAM's output register to every way valid, locked and
tag 0 just after time 0. Then it runs the normal `TAGST` sweep and a few loads
and stores. Neither assertion may fire.

Run from this directory:

```
make SIMULATOR=verilator
make SIMULATOR=vcs
```

The Makefile scans word tracking off/on and response acceptance every cycle or
every fourth cycle. A successful run prints `[BSG_FINISH]` and no
`[BSG_ERROR]` message.

Without the fix, both assertions fire during the sweep. Verilator stops at the
first one; xsim and VCS print the messages and continue.
