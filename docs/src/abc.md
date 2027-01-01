# Working with ABC

## Running any ABC command

ABC has hundreds of commands. [`run_command`](@ref) runs any of them, on a network or
on its own:

```@example abc
using LogicSynthesis
c = Circuit("example")
a, b = input!(c, "a"), input!(c, "b")
output!(c, "y", a ⊻ b)
ntk = Network(c)

run_command(ntk, "strash; resyn2; if -K 6")   # returns a new Network
```

```@example abc
print(run_command("version"))                 # returns the printed text
```

Most commands print a description with `-h`. ABC reports this as a failure, so the
text arrives in an [`ABCError`](@ref).

!!! danger "Commands that start with &"
    ABC's `&` commands make every latch start at 0. They also invert latches that
    started at 1, and do not report either change. [`deepsyn`](@ref) works around
    this. If you run others on networks with latches, apply [`zero_init`](@ref)
    first. It turns undefined values into 0, and the result then starts at 0 as well.

## Limits

- **ABC can end the Julia process.** It stops on some invalid input instead of
  reporting an error. Files are therefore tried in a separate process first, which
  takes about 0.1 s. Turn this off with `check=false` for files you trust. Raw
  commands have no such protection.
- **Calls run one at a time.** ABC keeps global state, so a lock protects it. Using
  the package from several tasks is safe but not faster.
- **Output is captured from the whole process.** Text that other tasks print while
  an ABC command runs may be lost.
- **Black boxes are not supported.** Networks that contain them raise an error.
- **Some Verilog only.** ABC reads simple structural Verilog. Convert other designs
  with a tool such as Yosys, for example to BLIF.
- **Verilog output has a clock.** Files with latches gain an input named `clock`.

## Versions

The package is tested with ABC from `ABC_jll` 1.1.2. It reads some of ABC's data
structures directly, so it accepts only 1.1 releases from 1.1.2 on.
