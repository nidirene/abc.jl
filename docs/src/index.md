# LogicSynthesis.jl

A high-level Julia interface to [Berkeley ABC](https://github.com/berkeley-abc/abc),
the logic synthesis and formal verification system. It makes circuits smaller and
faster, maps them to look-up tables or standard cells, and proves that they are
correct.

Circuits are ordinary Julia values. Every operation returns a new network and
leaves its input unchanged, and failures raise exceptions.

```julia
using LogicSynthesis

ntk = read_network("adder.blif")
opt = ntk |> balance |> rewrite |> refactor |> balance
isproved(cec(ntk, opt))               # formally equivalent?
write_network("adder_opt.aig", opt)
```

## Installation

The package is not registered. Install it from a local copy:

```julia
using Pkg
Pkg.develop(path="path/to/abc.jl")
```

ABC comes prebuilt through `ABC_jll`, for 64-bit Linux and macOS. Windows is not
supported.

## Where to go next

| I want to | Read |
|---|---|
| see the whole flow on one example | [Tutorial](tutorial.md) |
| describe a circuit in Julia, or inspect one | [Building circuits](circuits.md) |
| make a circuit smaller or faster | [Optimization](optimization.md) |
| target an FPGA or a cell library | [Technology mapping](mapping.md) |
| prove that two circuits are equal, or a property holds | [Verification](verification.md) |
| work with latches | [Sequential circuits](sequential.md) |
| run an ABC command that has no function here | [Working with ABC](abc.md) |
| look up a function | [Reference](reference.md) |
