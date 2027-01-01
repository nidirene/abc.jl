# Optimization

These functions turn a network into a smaller or shallower one that computes the
same outputs. They work on And-Inverter Graphs (AIGs), and convert other networks
first. Size is the number of AND gates, and depth the number of levels.

## Which one to use

| Goal | Use |
|---|---|
| A quick, solid result | `ntk \|> balance \|> rewrite \|> refactor \|> balance` |
| The smallest circuit | [`deepsyn`](@ref) |
| A choice between small and fast | [`explore`](@ref) |
| Fewer levels | [`balance`](@ref) |
| Merging logic that is equal but built differently | [`fraig`](@ref) |

For a sense of scale, these are results for `i10`, a benchmark circuit that comes
with ABC. It is one circuit, so yours may behave differently:

| Method | AND gates | Levels | Time |
|---|---|---|---|
| unchanged | 2675 | 50 | |
| `balance`, `rewrite`, `refactor`, `balance` | 2001 | 32 | 0.1 s |
| `explore(ntk; seconds=10)`, smallest | 1600 | 35 | 10 s |
| `deepsyn(ntk; seconds=10)` | 1467 | 38 | 10 s |

## Single steps

[`rewrite`](@ref), [`refactor`](@ref) and [`resub`](@ref) each find a different kind of
redundancy, so alternating them works better than repeating one.
[`orchestrate`](@ref) picks among the three at every node. Running [`balance`](@ref)
in between keeps the depth low.

```@setup optimization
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
ntk = multiplier(6)
```

```@example optimization
stats(ntk).nodes, stats(ntk |> orchestrate |> balance |> orchestrate).nodes
```

Options such as `zero_cost=true` accept changes that save nothing by themselves but
can open the way for later steps. `preserve_levels=false` allows more depth in
exchange for size.

## Searching for a recipe

[`explore`](@ref) applies random sequences of steps and keeps every result that no
other one beats in both size and depth:

```@example optimization
found = explore(ntk; seconds=3)
```

The list runs from smallest to fastest. Each [`Candidate`](@ref) has its network and
the recipe that led to it:

```@example optimization
best = first(found)
best.network, best.recipe[1:min(end, 4)]
```

A recipe can be repeated, for example on a similar circuit:

```@example optimization
again = foldl(run_command, best.recipe; init=ntk)
stats(again) == stats(best.network)
```

Fewer AND gates do not always mean fewer look-up tables or less area. If you will
map the circuit, pass the mapping as `mapper`, so that the search optimizes what
you care about:

```@example optimization
explore(ntk; seconds=3, mapper = n -> map_lut(n, 6))
```

!!! tip "Reproducible searches"
    With a time limit, the result depends on the speed of the computer. Pass
    `iterations` and a large enough `seconds` to get the same result every time.

## Checking the result

ABC is mature, but bugs happen. A proof with [`cec`](@ref) is cheap for most circuits:

```@example optimization
isproved(cec(ntk, best.network))
```
