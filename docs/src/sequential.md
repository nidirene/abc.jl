# Sequential circuits

Networks can contain latches, which store a value from one clock cycle to the next.
The functions in [Optimization](optimization.md) and [Technology mapping](mapping.md)
keep the latches and improve the logic between them. The functions here change the
latches as well.

```@example sequential
using LogicSynthesis

c = Circuit("redundant")
x = input!(c, "x")
a, b, unused = latch!(c, "a"), latch!(c, "b"), latch!(c, "unused")
next!(a, a ⊻ x)
next!(b, b ⊻ x)           # always equal to a
next!(unused, x)
output!(c, "y", a & b)
ntk = Network(c)

small = ntk |> scleanup |> scorr
stats(ntk).latches, stats(small).latches
```

| Function | Effect |
|---|---|
| [`scleanup`](@ref) | removes latches that are unused, constant or duplicated |
| [`scorr`](@ref) | merges signals that are equal in every reachable state |
| [`retime`](@ref) | moves latches across logic to need fewer of them |

`cec` cannot compare the results, because the latches no longer correspond. Use
[`dsec`](@ref):

```@example sequential
isproved(dsec(ntk, small))
```

## Initial values

Each latch starts at 0, at 1 or undefined. [`initial_state`](@ref) lists the values,
with `missing` for undefined ones.

ABC treats undefined values as 0 without saying so, which could make a result wrong
for the real hardware. This package therefore handles them explicitly:

- [`pdr`](@ref) and [`bmc`](@ref) consider both possible values.
- `scleanup`, `scorr`, `retime` and `dsec` raise an error.
- [`zero_init`](@ref) sets undefined values to 0, if that is what your hardware does.

## Simulating cycles

Give [`simulate`](@ref) one vector of inputs per cycle:

```@example sequential
simulate(ntk, [[true], [false], [true]])
```

`initial` sets other starting values. It is required if any is undefined.
