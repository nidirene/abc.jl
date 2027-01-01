# ABC lists sets of unreachable states, one per line, as a 0, 1 or - for each
# latch. It encodes latches that start at 1 inverted. If some initial values are
# undefined, `undc` has appended a latch that is 0 in the first cycle only.
function read_certificate(path, latches, initial)
    clauses = Vector{Pair{String,Bool}}[]
    isfile(path) || return Certificate(clauses)  # no invariant was needed
    width = length(latches) + ('x' in initial)
    for line in eachline(path)
        m = match(r"^([01-]+) 1$", line)
        m === nothing && continue
        cube = m[1]
        length(cube) == width || throw(ABCError("unexpected invariant", line))
        'x' in initial && cube[end] == '0' && continue  # about the first cycle
        push!(clauses, [name => (value == '0') ⊻ (start == '1')
                        for (name, value, start) in zip(latches, cube, initial) if value != '-'])
    end
    return Certificate(clauses)
end

"""
    obligation(ntk, certificate) -> Network

The combinational network that [`check_certificate`](@ref) proves. Its inputs are
the inputs and latches of `ntk`. Its only output is 1 if, from an initial state or
a state that satisfies the certificate, an output of `ntk` is 1 or the next state
violates the certificate. The certificate is valid if this can never happen.

Write it to a file with [`write_network`](@ref) to check it with another tool.
"""
function obligation(ntk::Network, certificate::Certificate)
    c = Circuit(ntk)
    state = Dict{String,Signal}(l.name => l.output for l in latches(c))
    next = Dict{String,Signal}(l.name => l.next for l in latches(c))
    unknown = setdiff((n for clause in certificate.clauses for (n, _) in clause), keys(state))
    isempty(unknown) ||
        throw(ArgumentError("the network has no latch named $(repr(first(unknown)))"))

    zero, one = Signal(c, 0), Signal(c, 1)
    holds(values) = reduce(&, (reduce(|, (values[n] ⊻ !v for (n, v) in clause); init=zero)
                               for clause in certificate.clauses); init=one)
    initial = reduce(&, (l.output ⊻ !l.init for l in latches(c) if !ismissing(l.init)); init=one)
    bad = reduce(|, last.(outputs(c)); init=zero)
    violation = (initial | holds(state)) & (bad | !holds(next))

    # Turn the circuit into the check: latches become inputs.
    append!(c.inputs, [l.name => l.id for l in c.latches])
    empty!(c.latches)
    empty!(c.next)
    empty!(c.outputs)
    empty!(c.sinks)
    name = "violation"
    while haskey(c.sources, name)
        name *= "_"
    end
    output!(c, name, violation)
    return Network(c)
end

"""
    check_certificate(ntk, certificate; conflicts=nothing) -> VerificationResult

Check independently of [`pdr`](@ref) that a [`Certificate`](@ref) proves that no
output of `ntk` ever becomes 1. The conditions are built in Julia, and ABC's
combinational prover decides them.

When falsified, the counterexample is a state and input for which the conditions
fail. This means that the certificate is invalid, not that the property is false.
`conflicts` limits the effort, as in [`cec`](@ref).
"""
function check_certificate(ntk::Network, certificate::Certificate;
                           conflicts::Union{Nothing,Integer}=nothing)
    conflicts === nothing || conflicts > 0 ||
        throw(ArgumentError("conflicts must be positive, or nothing"))
    with_network(obligation(ntk, certificate)) do frame, ptr
        names = object_names(header(ptr).pis)
        values = prove_miter(frame, ntk_dup(ptr), conflicts)
        values isa Symbol && return VerificationResult(values, nothing)
        return VerificationResult(:falsified, [n => v for (n, v) in zip(names, values)])
    end
end
