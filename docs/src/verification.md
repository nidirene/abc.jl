# Verification

Simulation shows that a circuit works for some inputs. The functions on this page
prove it for all of them, or return a case that fails.

## Are two circuits equal?

| Circuits | Use |
|---|---|
| no latches, or the same latches in both | [`cec`](@ref) |
| different latches, for example after [`retime`](@ref) or [`scorr`](@ref) | [`dsec`](@ref) |

```@example verification
using LogicSynthesis

function parity(name, order)
    c = Circuit(name)
    x = [input!(c, "x$i") for i in 1:8]
    output!(c, "odd", foldl(⊻, x[order]))
    return Network(c)
end

result = cec(parity("up", 1:8), parity("down", 8:-1:1))
result.status
```

The status is `:proved`, `:falsified` or `:undecided`. Use [`isproved`](@ref) for a
yes-or-no answer. When falsified, `counterexample` holds the inputs for which the
outputs differ.

Ports are paired by name. Use `match=:order` if the files carry no names.

!!! note "Hard arithmetic"
    Equivalence of large multipliers can take extremely long. `conflicts` limits
    the effort, after which the result is `:undecided`.

## Does a property always hold?

For a property over time, build a circuit whose outputs are "bad" signals, which
must never become 1. In this ring of latches a single token moves around, and the
bad signal says that there are two:

```@example verification
c = Circuit("ring")
go = input!(c, "go")
q = [latch!(c, "q$i"; init = i == 1) for i in 1:4]
foreach(i -> next!(q[i], mux(go, q[mod1(i - 1, 4)], q[i])), 1:4)
output!(c, "two_tokens", reduce(|, q[i] & q[j] for i in 1:4 for j in 1:i-1))
ring = Network(c)

proof = pdr(ring)
proof.status
```

- [`pdr`](@ref) proves the property for any number of cycles, or finds a violation.
- [`bmc`](@ref) only searches for violations within a number of cycles. It often finds
  them faster.

A violation comes as a [`Trace`](@ref), which [`replay`](@ref) simulates. This counter
breaks its property when it reaches 3:

```@example verification
c = Circuit("counter")
en = input!(c, "en")
low, high = latch!(c, "low"), latch!(c, "high")
next!(low, low ⊻ en)
next!(high, high ⊻ (low & en))
output!(c, "three", low & high)
counter = Network(c)

violation = bmc(counter, 10)
violation.trace, replay(counter, violation.trace)
```

## Checking a proof independently

A proof from `pdr` comes with a [`Certificate`](@ref): facts about the latches that
together rule out every bad state.

```@example verification
proof.certificate.clauses
```

In each clause, at least one latch has the value shown. The certificate says that
this holds in every cycle after the first. For the ring, the clauses together say
that no two latches hold a token.

[`check_certificate`](@ref) verifies this without relying on `pdr`:

```@example verification
isproved(check_certificate(ring, proof.certificate))
```

It checks that the property holds in every initial state and in every state that
satisfies the clauses, and that one step from any of these leads to a state that
satisfies the clauses. Together this covers every reachable state.

The check still uses ABC's combinational prover. To leave ABC out of the final
step, export the question and give it to another tool. The certificate is valid if
the output `violation` can never be 1:

```julia
write_network("obligation.aig", obligation(ring, proof.certificate))
```
