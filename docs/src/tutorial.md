# Tutorial

This page builds a multiplier, makes it smaller, maps it to look-up tables and
proves that the result is still a multiplier.

## Build a circuit

A [`Circuit`](@ref) is built from inputs, operators and outputs. This one adds the
partial products of a multiplication row by row:

```@example tutorial
using LogicSynthesis

function multiplier(n)
    c = Circuit("multiplier")
    a = [input!(c, "a$i") for i in 0:n-1]
    b = [input!(c, "b$i") for i in 0:n-1]
    total = Any[false for _ in 1:2n]
    for i in 1:n
        carry = false
        for j in 1:n
            x, y = total[i+j-1], a[j] & b[i]
            total[i+j-1] = x ⊻ y ⊻ carry
            carry = (x & y) | (carry & (x ⊻ y))
        end
        total[i+n] = carry
    end
    foreach(k -> output!(c, "p$(k-1)", total[k]), 1:2n)
    return Network(c)
end

ntk = multiplier(4)
```

`Network(c)` hands the circuit to ABC. To start from a file instead, use
[`read_network`](@ref).

## Try it

[`simulate`](@ref) takes the inputs in the order of [`input_names`](@ref). Here that
is `a0` to `a3`, then `b0` to `b3`:

```@example tutorial
bits(x, n) = [isodd(x >> i) for i in 0:n-1]
number(v) = sum(v .<< (0:length(v)-1))

number(simulate(ntk, [bits(11, 4); bits(13, 4)]))
```

## Make it smaller

Optimizations return a new network, so they chain:

```@example tutorial
opt = ntk |> balance |> rewrite |> refactor |> balance
```

[`explore`](@ref) searches for good sequences by itself, and returns the best
trade-offs between size and depth:

```@example tutorial
found = explore(ntk; seconds=2)
```

## Map it to look-up tables

```@example tutorial
luts = map_lut(first(found).network, 4; effort=:high)
```

## Prove that it still multiplies

[`cec`](@ref) compares two networks for every possible input, not just for samples:

```@example tutorial
isproved(cec(ntk, luts))
```

A wrong circuit gives inputs that expose the error:

```@example tutorial
c = Circuit(ntk)
wrong = Circuit("wrong")
foreach(((name, _),) -> input!(wrong, name), inputs(c))
foreach(((name, _),) -> output!(wrong, name, false), outputs(c))
cec(ntk, Network(wrong)).counterexample
```

## Save the result

```@example tutorial
path = joinpath(mktempdir(), "multiplier.blif")
write_network(path, luts)
isproved(cec(ntk, read_network(path)))
```

The file extension selects the format. [`write_network`](@ref) lists them.
