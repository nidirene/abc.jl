flag(condition, text) = condition ? " $text" : ""

# Several ABC commands accept only AIGs.
aig_command(ntk, command) = run_command(ntk, "strash; $command")

"""
    strash(ntk) -> Network

Convert to an And-Inverter Graph by structural hashing.
"""
strash(ntk::Network) = run_command(ntk, "strash")

"""
    balance(ntk) -> Network

Reduce the number of AIG levels by rebalancing AND trees.
"""
balance(ntk::Network) = aig_command(ntk, "balance")

"""
    rewrite(ntk; preserve_levels=true, zero_cost=false) -> Network

Reduce AIG size by rewriting small subgraphs. `zero_cost` also accepts
replacements that save nothing, which can enable later improvements.
"""
rewrite(ntk::Network; preserve_levels::Bool=true, zero_cost::Bool=false) =
    aig_command(ntk, "rewrite" * flag(!preserve_levels, "-l") * flag(zero_cost, "-z"))

"""
    refactor(ntk; max_support=10, preserve_levels=true, zero_cost=false) -> Network

Reduce AIG size by resynthesizing larger cones, of up to `max_support` inputs
(2 to 15).
"""
function refactor(ntk::Network; max_support::Integer=10, preserve_levels::Bool=true,
                  zero_cost::Bool=false)
    2 <= max_support <= 15 || throw(ArgumentError("max_support must be between 2 and 15"))
    aig_command(ntk, "refactor -N $max_support" * flag(!preserve_levels, "-l") *
                     flag(zero_cost, "-z"))
end

"""
    resub(ntk; max_cut=8, max_added=1, preserve_levels=true) -> Network

Reduce AIG size by expressing nodes through existing ones. `max_cut` is the cut
size (4 to 16) and `max_added` the number of nodes that may be added (0 to 3).
"""
function resub(ntk::Network; max_cut::Integer=8, max_added::Integer=1,
               preserve_levels::Bool=true)
    4 <= max_cut <= 16 || throw(ArgumentError("max_cut must be between 4 and 16"))
    0 <= max_added <= 3 || throw(ArgumentError("max_added must be between 0 and 3"))
    aig_command(ntk, "resub -K $max_cut -N $max_added" * flag(!preserve_levels, "-l"))
end

"""
    fraig(ntk) -> Network

Merge functionally equivalent AIG nodes, proven equal by SAT. Uses ABC's
`ifraig`, because ABC documents a soundness bug in its older `fraig` command.
"""
fraig(ntk::Network) = aig_command(ntk, "ifraig")

"""
    map_lut(ntk, k=6; area=false) -> Network

Map to look-up tables with at most `k` inputs (2 to 16). Minimizes depth first,
or area if `area` is set.
"""
function map_lut(ntk::Network, k::Integer=6; area::Bool=false)
    2 <= k <= 16 || throw(ArgumentError("k must be between 2 and 16"))
    aig_command(ntk, "if -K $k" * flag(area, "-a"))
end

"""
    map_cells(ntk; area=false) -> Network

Map to the standard cells loaded with [`load_library`](@ref). Minimizes delay
first, or area if `area` is set.
"""
function map_cells(ntk::Network; area::Bool=false)
    with_abc() do _
        first(library_pointers()) == C_NULL &&
            throw(ArgumentError("no cell library is loaded; call load_library first"))
        aig_command(ntk, "map" * flag(area, "-a"))
    end
end
