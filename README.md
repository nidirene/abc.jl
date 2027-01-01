# LogicSynthesis.jl

A high-level Julia interface to [Berkeley ABC](https://github.com/berkeley-abc/abc),
the logic synthesis and formal verification system.

Circuits are ordinary Julia values. Every operation returns a new network and
leaves its input unchanged, and failures raise exceptions.

```julia
using LogicSynthesis

ntk = read_network("adder.blif")
opt = ntk |> balance |> rewrite |> refactor |> balance

stats(opt)                # inputs, outputs, latches, nodes, levels
isproved(cec(ntk, opt))   # formally equivalent?

write_network("adder_opt.aig", opt)
```

The [documentation](docs/src/index.md) has a tutorial, guides and a reference. To
build it as a website in `docs/build`:

```
julia --project=docs -e 'using Pkg; Pkg.develop(path="."); Pkg.instantiate()'
julia --project=docs docs/make.jl
```

## Installation

The package is not registered. From a local copy:

```julia
using Pkg
Pkg.develop(path="path/to/abc.jl")
```

ABC itself comes prebuilt through `ABC_jll`. That package covers 64-bit Linux and
macOS, not Windows.

## What it covers

| Task | Functions |
|---|---|
| Files (`.aig`, `.blif`, `.v`, `.bench`, `.eqn`, `.pla`) | `read_network`, `write_network` |
| Building and inspecting circuits in Julia | `Circuit`, `input!`, `latch!`, `next!`, `output!`, `mux`, `gates` |
| AIG optimization | `strash`, `balance`, `rewrite`, `refactor`, `resub`, `orchestrate`, `deepsyn`, `fraig` |
| Searching for the best size and depth | `explore` |
| Technology mapping | `map_lut`, `load_library`, `map_cells` |
| Inspection | `stats`, `input_names`, `output_names`, `initial_state`, `simulate` |
| Sequential synthesis | `scleanup`, `scorr`, `retime`, `zero_init` |
| Equivalence checking | `cec` (combinational), `dsec` (sequential) |
| Model checking | `bmc`, `pdr`, `replay` |
| Checking proofs independently | `check_certificate`, `obligation` |
| Any other ABC command | `run_command`, `current_network` |

### Building circuits in Julia

```julia
c = Circuit("full_adder")
a, b, cin = input!(c, "a"), input!(c, "b"), input!(c, "cin")
output!(c, "sum", a ⊻ b ⊻ cin)
output!(c, "cout", (a & b) | (cin & (a ⊻ b)))
ntk = Network(c)
```

Latches are created first and connected afterwards, so they can feed back:

```julia
c = Circuit("toggle")
en = input!(c, "en")
q = latch!(c, "q"; init=false)    # or true, or missing if undefined
next!(q, q ⊻ en)
output!(c, "out", q)
```

`Circuit(ntk)` goes the other way and copies any network into Julia, where you can
extend it or walk its AND gates in dependency order:

```julia
for g in gates(Circuit(ntk))
    x, y = g.inputs
    println(nodeid(g.output), " = ", x, " & ", y)
end
```

### Searching for better results

```julia
deepsyn(ntk; seconds=10)          # the smallest circuit it can find
found = explore(ntk; seconds=30)  # the best trade-offs, from smallest to fastest
found[1].network, found[1].recipe

explore(ntk; mapper = n -> map_lut(n, 6))   # optimize for LUTs instead
```

### Mapping

```julia
map_lut(opt, 6)                   # 6-input look-up tables
map_lut(opt, 6; effort=:high)     # slower, never worse

load_library("cells.lib")         # Liberty or .genlib
mapped = map_cells(opt)
stats(mapped).area, stats(mapped).delay
```

ABC holds one cell library at a time. Loading another one invalidates networks
mapped with the previous one; using them throws an error.

### Equivalence checking

`cec` returns a result whose `status` is `:proved`, `:falsified` or `:undecided`.
When falsified, it includes the input values that expose the difference:

```julia
r = cec(ntk, broken)
r.status           # :falsified
r.counterexample   # ["a0" => true, "a1" => false, ...]
```

Ports are paired by name. Use `match=:order` for files without port names.

### Sequential circuits

```julia
small = ntk |> scleanup |> scorr |> retime
isproved(dsec(ntk, small))    # same outputs in every cycle?
```

`cec` needs matching latches. `dsec` does not, so use it after `scorr` or `retime`.

For model checking, build a circuit whose outputs are "bad" signals that should
always stay 0:

```julia
bmc(ntk, 20)                  # look for a violation within 20 cycles
r = pdr(ntk; timeout=60)      # prove that none exists, or find one
r.status                      # :proved, :falsified or :undecided
replay(ntk, r.trace)          # when falsified: output values of each cycle
check_certificate(ntk, r.certificate)   # when proved: verify the proof
```

Latches with no defined initial value may start at either value in `bmc` and
`pdr`. The other sequential functions reject them, because ABC would silently
assume 0. Use `zero_init` to make that choice explicitly.

### Raw ABC commands

```julia
run_command(ntk, "strash; resyn2; if -K 6")   # returns a new Network
run_command("read_blif a.blif; print_stats")  # returns the printed text
```

## Things to know

- **ABC can abort the process.** ABC asserts on some invalid input. Files are
  therefore tried in a separate process first (disable with `check=false`), but
  raw commands have no such protection.
- **Raw `&` commands change initial values.** They make every latch start at 0 and
  invert those that started at 1. Apply `zero_init` first if there are latches.
- **Calls run one at a time.** ABC keeps global state, so a lock serializes
  calls. Using the package from several tasks is safe but not faster.
- **Output is captured by redirecting the process's standard streams.** Text
  printed by other tasks while an ABC command runs may be lost.

## Tests

```julia
using Pkg
Pkg.test("LogicSynthesis")
Pkg.test("LogicSynthesis"; test_args=["mapping"])   # one file
```

## License

MIT. ABC has its own permissive license from the University of California.
