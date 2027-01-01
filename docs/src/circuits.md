# Building circuits

A [`Circuit`](@ref) is a graph of AND gates and inverters that lives in Julia. Use
it to describe circuits without a file, or to inspect networks gate by gate.

## Signals and operators

[`input!`](@ref) returns a [`Signal`](@ref). Combine signals with `&`, `|`, `⊻`, `!`
and [`mux`](@ref), and name the results with [`output!`](@ref):

```@example circuits
using LogicSynthesis

c = Circuit("full_adder")
a, b, cin = input!(c, "a"), input!(c, "b"), input!(c, "cin")
output!(c, "sum", a ⊻ b ⊻ cin)
output!(c, "cout", (a & b) | (cin & (a ⊻ b)))
c
```

Signals are plain values, so loops, functions and arrays of signals all work.
`Bool` values can be mixed in, which makes it easy to start a carry chain with
`false`.

Equal gates are created once, and constants are simplified away:

```@example circuits
(a & b) === (b & a), a & false
```

## Latches

Create a latch first and set its next value later, so that it can depend on
itself:

```@example circuits
t = Circuit("toggle")
en = input!(t, "en")
q = latch!(t, "q"; init=false)
next!(q, q ⊻ en)
output!(t, "out", q)
simulate(Network(t), [[true], [true], [false], [true]])
```

`init` is the value in the first cycle: `false`, `true`, or `missing` if the
hardware does not define it.

## Inspecting a network

`Circuit(ntk)` copies any network into Julia. [`gates`](@ref) lists the AND gates, each
after the ones it depends on, so a single loop can evaluate or export a circuit:

```@example circuits
ntk = Network(c)
for g in gates(Circuit(ntk))
    x, y = g.inputs
    println(nodeid(g.output), " = ", x, " & ", y)
end
```

[`nodeid`](@ref) gives the number of the node behind a signal and [`isinverted`](@ref)
tells whether the signal is inverted. For example, this counts how many gates use
each node:

```@example circuits
uses = Dict{Int,Int}()
for g in gates(Circuit(ntk)), s in g.inputs
    uses[nodeid(s)] = get(uses, nodeid(s), 0) + 1
end
maximum(values(uses))
```

[`inputs`](@ref), [`outputs`](@ref) and [`latches`](@ref) list the ports and latches. You
can also add to the copy and turn it back with `Network(circuit)`.

## Names

Names must be unique and must not contain spaces, `#`, `=`, `\` or quotes, because
file formats give these a meaning. ABC calls the input of a latch `q` `q_in`, so no
port can have that name.
