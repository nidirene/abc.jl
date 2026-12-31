"""
    Network

A logic network held by ABC: an And-Inverter Graph (AIG), a network of general
logic nodes or LUTs, or a network mapped to standard cells. Create one with
[`read_network`](@ref). Its memory is released automatically.
"""
mutable struct Network
    ptr::Ptr0
    library::Int  # generation of the cell library it points into; 0 if unmapped

    # Takes ownership of `ptr`.
    function Network(ptr::Ptr0)
        ptr == C_NULL && throw(ArgumentError("null network"))
        ntk = new(ptr, is_mapped(header(ptr)) ? LIBRARY_GENERATION[] : 0)
        return finalizer(release, ntk)
    end
end

function release(ntk::Network)
    if trylock(PENDING_LOCK)
        try
            push!(PENDING, ntk.ptr)
        finally
            unlock(PENDING_LOCK)
        end
    else
        finalizer(release, ntk)  # try again at the next collection
    end
    return nothing
end

# Run `f(frame, ptr)` with the session locked and the network kept alive.
function with_network(f, ntk::Network)
    with_abc() do frame
        if ntk.library != 0 && ntk.library != LIBRARY_GENERATION[]
            throw(ArgumentError("this network was mapped with a cell library that has " *
                                "since been replaced; map the original network again"))
        end
        GC.@preserve ntk f(frame, ntk.ptr)
    end
end

# ABC asserts, killing the process, if black boxes reach most algorithms.
function require_no_black_boxes(ptr::Ptr0)
    h = header(ptr)
    vec_length(h.boxes) == count_objects(h, OBJ_LATCH) ||
        throw(ArgumentError("networks with black boxes are not supported"))
end

function take_current(frame::Ptr0, command, output)
    ptr = frame_network(frame)
    ptr == C_NULL && throw(ABCError("no network was produced by: $command", output))
    result = Network(ntk_dup(ptr))
    frame_clear(frame)
    return result
end

"""
    run_command(ntk, command) -> Network

Run a raw ABC command line on a copy of `ntk` and return the resulting network:

```julia
run_command(ntk, "resyn2; dch; if -K 6")
```
"""
function run_command(ntk::Network, command::AbstractString)
    with_network(ntk) do frame, ptr
        require_no_black_boxes(ptr)
        frame_clear(frame)
        frame_replace(frame, ntk_dup(ptr))
        output = execute_checked(frame, command)
        return take_current(frame, command, output)
    end
end

"""
    current_network() -> Network

Copy the session's current network, as left by [`run_command`](@ref).
"""
function current_network()
    with_abc() do frame
        ptr = frame_network(frame)
        ptr == C_NULL && throw(ArgumentError("the ABC session has no current network"))
        return Network(ntk_dup(ptr))
    end
end

"""
    NetworkStats

Size of a network. `kind` is `:aig`, `:logic` or `:mapped`. `nodes` counts AND
gates, logic nodes (LUTs after [`map_lut`](@ref)) or cells respectively. `area`
and `delay` are `nothing` unless mapped. They use the library's units, except
that ABC converts Liberty delays to picoseconds.
"""
struct NetworkStats
    kind::Symbol
    inputs::Int
    outputs::Int
    latches::Int
    nodes::Int
    levels::Int
    area::Union{Nothing,Float64}
    delay::Union{Nothing,Float64}
end

"""
    stats(ntk) -> NetworkStats
"""
function stats(ntk::Network)
    with_network(ntk) do _, ptr
        h = header(ptr)
        kind = is_aig(h) ? :aig : is_mapped(h) ? :mapped : :logic
        area = delay = nothing
        if kind === :mapped
            area = ntk_area(ptr)
            copy = ntk_dup(ptr)  # timing analysis annotates the network
            delay = Float64(ntk_delay(copy))
            ntk_delete(copy)
        end
        return NetworkStats(kind, vec_length(h.pis), vec_length(h.pos),
                            count_objects(h, OBJ_LATCH), count_objects(h, OBJ_NODE),
                            ntk_level(ptr), area, delay)
    end
end

"""
    input_names(ntk) -> Vector{String}
"""
input_names(ntk::Network) = with_network((_, p) -> object_names(header(p).pis), ntk)

"""
    output_names(ntk) -> Vector{String}
"""
output_names(ntk::Network) = with_network((_, p) -> object_names(header(p).pos), ntk)

function Base.show(io::IO, ntk::Network)
    if ntk.library != 0 && ntk.library != LIBRARY_GENERATION[]
        return print(io, "Network(mapped with a replaced cell library)")
    end
    s = stats(ntk)
    print(io, "Network(", s.kind, ": ", s.inputs, " inputs, ", s.outputs, " outputs, ",
          s.latches, " latches, ", s.nodes, " nodes, ", s.levels, " levels)")
end
