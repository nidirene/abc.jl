"""
    Candidate

One result of [`explore`](@ref): the `network`, its `size` and `depth`, and the
`recipe` that produced it, a list of ABC command lines. To repeat it:

```julia
foldl(run_command, candidate.recipe; init=ntk)   # then apply `mapper`, if any
```
"""
struct Candidate
    network::Network
    size::Union{Int,Float64}
    depth::Union{Int,Float64}
    recipe::Vector{String}
end

Base.show(io::IO, c::Candidate) =
    print(io, "Candidate(size ", c.size, ", depth ", c.depth, ", ",
          length(c.recipe), " steps)")

# These keep the initial values of latches, unlike ABC's `&` commands.
const EXPLORE_STEPS = [
    "balance", "rewrite", "rewrite -z", "rewrite -l", "refactor", "refactor -z",
    "refactor -l", "resub -K 6", "resub -K 8 -N 2", "resub -K 12 -N 2",
    "orchestrate", "dc2", "dch; if -K 6; mfs2 -a; strash",
    "dch; if -a -K 4; mfs2 -a; strash"]

"""
    explore(ntk; seconds=30, mapper=identity, steps=..., iterations=nothing, seed=1)
        -> Vector{Candidate}

Search for small and fast versions of a network by applying random sequences of
optimization steps. Returns the best trade-offs, from smallest to fastest: each
[`Candidate`](@ref) is smaller or has less depth than every other one.

`size` and `depth` are AND gates and levels. To optimize for a technology
instead, pass the mapping as `mapper`. Size and depth are then LUTs and levels, or
area and delay for cells:

```julia
explore(ntk; mapper = n -> map_lut(n, 6))
explore(ntk; mapper = map_cells)
```

`steps` replaces the ABC command lines to choose from. Each must turn an AIG into
an AIG. The search stops after `seconds`, or after `iterations` attempts if given.
The result is reproducible for the same `seed` only if `iterations` is what ends it.
"""
function explore(ntk::Network; seconds::Real=30, mapper=identity,
                 steps::AbstractVector{<:AbstractString}=EXPLORE_STEPS,
                 iterations::Union{Nothing,Integer}=nothing, seed::Integer=1)
    seconds > 0 || throw(ArgumentError("seconds must be positive"))
    isempty(steps) && throw(ArgumentError("steps must not be empty"))
    iterations === nothing || iterations >= 0 ||
        throw(ArgumentError("iterations must not be negative"))
    deadline = time() + seconds
    rng = Xoshiro(seed)

    # Each candidate comes with an AIG of the same quality, and its recipe, from
    # which the search continues.
    front = Tuple{Candidate,Network,Vector{String}}[]
    add_candidate!(front, strash(ntk), ["strash"], mapper)
    attempt = 0
    while time() < deadline && (iterations === nothing || attempt < iterations)
        attempt += 1
        _, aig, recipe = rand(rng, front)
        added = [String(rand(rng, steps)) for _ in 1:rand(rng, 1:3)]
        next = aig
        for step in added
            previous, next = next, run_command(next, step)
            # Julia's collector does not see ABC's memory, so free it early.
            previous === aig || finalize(previous)
        end
        add_candidate!(front, next, [recipe; added], mapper)
    end
    return sort!(first.(front); by=c -> (c.size, c.depth))
end

# Adds a candidate unless another one is at least as good in both respects. If one
# is equally good, it stays, but the search continues from the new AIG. This lets it
# leave a plateau without making the reported recipe longer.
function add_candidate!(front, aig::Network, recipe, mapper)
    network = mapper(aig)
    s = stats(network)
    size, depth = s.kind === :mapped ? (s.area, s.delay) : (s.nodes, s.levels)
    same = findfirst(((c, _, _),) -> (c.size, c.depth) == (size, depth), front)
    if same !== nothing
        front[same] = (front[same][1], aig, recipe)
    elseif !any(((c, _, _),) -> c.size <= size && c.depth <= depth, front)
        filter!(((c, _, _),) -> c.size < size || c.depth < depth, front)
        push!(front, (Candidate(network, size, depth, recipe), aig, recipe))
        return
    else
        finalize(aig)
    end
    network === aig || finalize(network)
    return
end
