latch_count(ptr::Ptr0) = count_objects(header(ptr), OBJ_LATCH)

# Latch outputs follow the primary inputs among the combinational inputs.
latch_names(ptr::Ptr0) = object_names(header(ptr).cis)[vec_length(header(ptr).pis)+1:end]

"""
    initial_state(ntk) -> Vector{Pair{String,Union{Bool,Missing}}}

Each latch with its initial value, or `missing` if the design leaves it
undefined.
"""
function initial_state(ntk::Network)
    with_network(ntk) do _, ptr
        require_no_black_boxes(ptr)
        value(c) = c == 'x' ? missing : c == '1'
        return Pair{String,Union{Bool,Missing}}[
            n => value(c) for (n, c) in zip(latch_names(ptr), ntk_initial_values(ptr))]
    end
end

# ABC treats undefined initial values as 0 without saying so, which can make its
# results wrong for the real design.
require_defined_state(ptr::Ptr0) = 'x' in ntk_initial_values(ptr) && throw(ArgumentError(
    "some latches have no defined initial value; use zero_init to start them at 0"))

function sequential_command(ntk::Network, command)
    has_latches = with_network(ntk) do _, ptr
        require_no_black_boxes(ptr)
        require_defined_state(ptr)
        latch_count(ptr) > 0
    end
    return has_latches ? aig_command(ntk, command) : strash(ntk)
end

"""
    zero_init(ntk) -> Network

Convert to an AIG whose latches all start at 0. Latches starting at 1 are
inverted, which preserves behaviour. Undefined initial values become 0, which
is a choice about the design: later proofs hold only for that choice.
"""
function zero_init(ntk::Network)
    has_latches = with_network((_, ptr) -> latch_count(ptr) > 0, ntk)
    return has_latches ? aig_command(ntk, "zero") : strash(ntk)
end

"""
    scleanup(ntk) -> Network

Remove latches and logic that do not affect the outputs, are stuck at a
constant, or duplicate another latch.
"""
scleanup(ntk::Network) = sequential_command(ntk, "scleanup")

"""
    scorr(ntk; frames=1) -> Network

Merge nodes that are equal in every reachable state, proven by induction over
`frames` time frames. More frames find more merges and take longer. ABC leaves
networks without inputs unchanged.
"""
function scorr(ntk::Network; frames::Integer=1)
    frames > 0 || throw(ArgumentError("frames must be positive"))
    return sequential_command(ntk, "scorr -F $frames")
end

"""
    retime(ntk) -> Network

Move latches across logic to reduce their number, without changing behaviour at
the outputs. Latches are renamed.
"""
retime(ntk::Network) = sequential_command(ntk, "dretime")
# ABC's forward mode (`dretime -m`) is left out: it aborts if no latch remains.

"""
    Trace

A run that violates a property. `inputs` holds the input values for each clock
cycle, and `output` is the output that became 1 in the last one (for
[`dsec`](@ref), the output that differs). `initial_state` gives the starting value
of each latch.
"""
struct Trace
    output::String
    initial_state::Vector{Pair{String,Bool}}
    inputs::Vector{Vector{Pair{String,Bool}}}
end

Base.show(io::IO, t::Trace) =
    print(io, "Trace(", repr(t.output), ", ", length(t.inputs), " cycles)")

"""
    Certificate

Evidence for a proof by [`pdr`](@ref), which [`check_certificate`](@ref) can verify
without trusting `pdr`. It states that in every cycle after the first, the latches
satisfy all `clauses`. A clause is a list of `latch => value` pairs of which at
least one holds.
"""
struct Certificate
    clauses::Vector{Vector{Pair{String,Bool}}}
end

Base.show(io::IO, c::Certificate) =
    print(io, "Certificate(", length(c.clauses), " clauses)")

"""
    ModelCheckResult

Outcome of [`bmc`](@ref), [`pdr`](@ref) or [`dsec`](@ref). `status` is `:proved`,
`:falsified` or `:undecided`. `trace` is the [`Trace`](@ref) when falsified.
`certificate` is the [`Certificate`](@ref) when proved by `pdr`.
"""
struct ModelCheckResult
    status::Symbol
    trace::Union{Nothing,Trace}
    certificate::Union{Nothing,Certificate}
end
ModelCheckResult(status, trace) = ModelCheckResult(status, trace, nothing)

isproved(result::ModelCheckResult) = result.status === :proved

function timeout_flag(timeout)
    timeout === nothing && return ""
    timeout > 0 || throw(ArgumentError("timeout must be positive, or nothing"))
    return " -T $(ceil(Int, timeout))"
end

"""
    bmc(ntk, cycles; timeout=60) -> ModelCheckResult

Bounded model checking: search for a run of at most `cycles` clock cycles in
which any output becomes 1. Outputs are "bad" signals that should stay 0.

`:undecided` means that no violation was found, either within the bound or before
the `timeout` in seconds (`nothing` for no limit). Use [`pdr`](@ref) to prove that
none exists. Latches with undefined initial values may start at either value.
"""
function bmc(ntk::Network, cycles::Integer; timeout::Union{Nothing,Real}=60)
    cycles > 0 || throw(ArgumentError("cycles must be positive"))
    with_network((_, ptr) -> latch_count(ptr) > 0, ntk) ||
        throw(ArgumentError("the network has no latches; use pdr"))
    return check_outputs(ntk, "bmc3 -F $cycles" * timeout_flag(timeout))
end

"""
    pdr(ntk; timeout=60) -> ModelCheckResult

Property-directed reachability (IC3): prove that no output ever becomes 1, or
find a run in which one does. Outputs are "bad" signals that should stay 0.

`:undecided` means that the `timeout` in seconds was reached (`nothing` for no
limit). Latches with undefined initial values may start at either value.

A proof comes with a `certificate`, which [`check_certificate`](@ref) verifies
independently.
"""
function pdr(ntk::Network; timeout::Union{Nothing,Real}=60)
    limit = timeout_flag(timeout)
    if with_network((_, p) -> latch_count(p) == 0, ntk)
        # Needs no invariant, and ABC can crash when asked to write one.
        result = check_outputs(ntk, "pdr" * limit)
        isproved(result) || return result
        return ModelCheckResult(:proved, nothing, Certificate([]))
    end
    mktempdir() do dir
        path = joinpath(dir, "invariant.pla")
        result = check_outputs(ntk, "pdr -d -e -I $(quote_path(path))" * limit)
        isproved(result) || return result
        names, initial = with_network((_, p) -> (latch_names(p), ntk_initial_values(p)), ntk)
        return ModelCheckResult(:proved, nothing, read_certificate(path, names, initial))
    end
end

function check_outputs(ntk::Network, command)
    with_network(ntk) do frame, ptr
        require_no_black_boxes(ptr)
        inputs, latches = object_names(header(ptr).pis), latch_names(ptr)
        initial = ntk_initial_values(ptr)
        frame_clear(frame)
        frame_replace(frame, ntk_dup(ptr))
        execute_checked(frame, "strash")
        if 'x' in initial
            # Replaces each undefined value by an extra input, read in cycle 1.
            execute_checked(frame, "logic; undc; strash")
        end
        found = run_checker(frame, command)
        found isa Symbol && return ModelCheckResult(found, nothing)
        output, cycles = found
        extra = Iterators.Stateful(cycles[1][length(inputs)+1:end])
        state = [n => (c == 'x' ? popfirst!(extra) : c == '1')
                 for (n, c) in zip(latches, initial)]
        steps = [[n => v for (n, v) in zip(inputs, values)] for values in cycles]
        name = object_names(header(ptr).pos)[output+1]
        return ModelCheckResult(:falsified, Trace(name, state, steps))
    end
end

# Returns :proved, :undecided, or the zero-based failing output with the input
# values of each cycle. Leaves the session without a network.
function run_checker(frame::Ptr0, command)
    try
        npis = vec_length(header(frame_network(frame)).pis)
        output = execute_checked(frame, command)
        occursin("FAILED", output) && throw(ABCError("invalid counterexample", output))
        status = frame_status(frame)
        status == 1 && return :proved
        status == -1 && return :undecided
        cex = frame_cex(frame)
        (status == 0 && cex != C_NULL) ||
            throw(ABCError("the checker returned no usable result", output))
        h, bit = open_cex(cex)
        h.npis == npis || throw(ABCError("unexpected counterexample", output))
        cycles = [[bit(h.nregs + t * npis + i) for i in 0:npis-1] for t in 0:h.frame]
        return Int(h.output), cycles
    finally
        frame_clear(frame)
    end
end

"""
    dsec(a, b; match=:name, timeout=60) -> ModelCheckResult

Sequential equivalence check: whether `a` and `b`, from their initial states,
produce the same outputs in every cycle for every input sequence. Unlike
[`cec`](@ref), the latches need not correspond, so this can check the results of
[`retime`](@ref) and [`scorr`](@ref).

Inputs and outputs are paired by name, or by position with `match=:order`. When
falsified, the trace ends in a cycle where the outputs differ. It uses the names
and initial state of `a`. The `timeout`, in seconds, covers the final proof but
not the simplification before it.
"""
function dsec(a::Network, b::Network; match::Symbol=:name,
             timeout::Union{Nothing,Real}=60)
    match in (:name, :order) || throw(ArgumentError("match must be :name or :order"))
    limit = timeout_flag(timeout)
    with_network(a) do frame, pa
        with_network(b) do _, pb
            foreach(require_no_black_boxes, (pa, pb))
            foreach(require_defined_state, (pa, pb))
            shape(p) = (h = header(p); (vec_length(h.pis), vec_length(h.pos)))
            shape(pa) == shape(pb) || throw(ArgumentError(
                "networks have different (inputs, outputs): $(shape(pa)) and $(shape(pb))"))
            names = object_names(header(pa).pis)
            miter, ordered, sorted = build_miter(pa, pb, match, false)
            has_latches = latch_count(miter) > 0
            frame_clear(frame)
            frame_replace(frame, miter)
            has_latches && execute_checked(frame, "scorr")
            found = run_checker(frame, "pdr" * limit)
            found isa Symbol && return ModelCheckResult(found, nothing)
            steps = map(found[2]) do values
                by_name = Dict(zip(sorted, values))
                [n => by_name[m] for (n, m) in zip(names, ordered)]
            end
            state = [n => c == '1' for (n, c) in zip(latch_names(pa), ntk_initial_values(pa))]
            trace = Trace(differing_output(a, b, steps, match), state, steps)
            return ModelCheckResult(:falsified, trace)
        end
    end
end

# The miter has a single output, so simulate to find which one differs. This
# also confirms the counterexample independently of the prover.
function differing_output(a::Network, b::Network, steps, match::Symbol)
    names_a, names_b = output_names(a), output_names(b)
    values_a = last(simulate(a, [last.(step) for step in steps]))
    if match === :order
        values_b = last(simulate(b, [last.(step) for step in steps]))
    else
        inputs_b = input_names(b)
        reordered = [(d = Dict(step); Bool[d[n] for n in inputs_b]) for step in steps]
        by_name = Dict(zip(names_b, last(simulate(b, reordered))))
        values_b = [by_name[n] for n in names_a]
    end
    i = findfirst(values_a .!= values_b)
    i === nothing && throw(ABCError("the counterexample could not be reproduced", ""))
    return names_a[i]
end

"""
    simulate(ntk, inputs; initial=nothing) -> Vector{Vector{Bool}}

Output values for each clock cycle, given a vector of input values per cycle.
`initial` sets the starting value of each latch, in the order of
[`initial_state`](@ref); it is required if any is undefined.
"""
function simulate(ntk::Network, inputs::AbstractVector{<:AbstractVector{Bool}};
                  initial::Union{Nothing,AbstractVector{Bool}}=nothing)
    with_network(ntk) do _, ptr
        require_no_black_boxes(ptr)
        h = header(ptr)
        if initial === nothing
            values = ntk_initial_values(ptr)
            'x' in values && throw(ArgumentError(
                "some latches have no defined initial value; pass `initial`"))
            state = Bool[c == '1' for c in values]
        else
            state = collect(Bool, initial)
            length(state) == latch_count(ptr) || throw(DimensionMismatch(
                "network has $(latch_count(ptr)) latches, got $(length(state)) values"))
        end
        noutputs = vec_length(h.pos)
        outputs = Vector{Bool}[]
        for step in inputs
            result = simulate_step(ptr, h, step, state)
            push!(outputs, result[1:noutputs])
            state = result[noutputs+1:end]
        end
        return outputs
    end
end

"""
    replay(ntk, trace) -> Vector{Vector{Bool}}

Simulate a [`Trace`](@ref) and return the output values of each cycle. Inputs are
matched by name. `ntk` may be either network given to [`dsec`](@ref): latches with
a defined initial value start there, and the others start as in the trace.
"""
function replay(ntk::Network, trace::Trace)
    known = Dict(trace.initial_state)
    initial = Bool[]
    for (name, value) in initial_state(ntk)
        ismissing(value) && !haskey(known, name) &&
            throw(ArgumentError("the trace has no initial value for latch $name"))
        push!(initial, ismissing(value) ? known[name] : value)
    end
    names = input_names(ntk)
    inputs = [(d = Dict(step); Bool[d[n] for n in names]) for step in trace.inputs]
    return simulate(ntk, inputs; initial)
end
