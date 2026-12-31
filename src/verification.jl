"""
    VerificationResult

Outcome of a check. `status` is `:proved`, `:falsified` or `:undecided` (a
resource limit was reached). When falsified, `counterexample` lists the value of
each input.
"""
struct VerificationResult
    status::Symbol
    counterexample::Union{Nothing,Vector{Pair{String,Bool}}}
end

"""
    isproved(result) -> Bool

Whether the property was proved. `false` covers both falsified and undecided.
"""
isproved(result::VerificationResult) = result.status === :proved

"""
    cec(a, b; match=:name, conflicts=nothing) -> VerificationResult

Combinational equivalence check: whether `a` and `b` compute the same outputs
for every input.

Inputs and outputs are paired by name, or by position with `match=:order`, which
suits files that carry no names. Latches must correspond one to one: their
outputs count as inputs, and appear in the counterexample, and their inputs
count as outputs.

By default the proof runs until it finishes, which can take very long on hard
arithmetic. `conflicts` limits the final SAT proof to that many conflicts, after
which the result is `:undecided`.
"""
function cec(a::Network, b::Network; match::Symbol=:name,
             conflicts::Union{Nothing,Integer}=nothing)
    match in (:name, :order) || throw(ArgumentError("match must be :name or :order"))
    conflicts === nothing || conflicts > 0 ||
        throw(ArgumentError("conflicts must be positive, or nothing"))
    with_network(a) do frame, pa
        with_network(b) do _, pb
            require_no_black_boxes(pa)
            require_no_black_boxes(pb)
            names = object_names(header(pa).cis)
            shape(p) = (h = header(p); (vec_length(h.pis), vec_length(h.pos),
                                        count_objects(h, OBJ_LATCH)))
            shape(pa) == shape(pb) || throw(ArgumentError(
                "networks have different (inputs, outputs, latches): " *
                "$(shape(pa)) and $(shape(pb))"))
            miter, ordered, sorted = build_miter(pa, pb, match, true)
            values = prove_miter(frame, miter, conflicts)
            values isa Symbol && return VerificationResult(values, nothing)
            # The miter sorts inputs by name; restore the order of `a`.
            by_name = Dict(zip(sorted, values))
            cex = [n => by_name[m] for (n, m) in zip(names, ordered)]
            return VerificationResult(:falsified, cex)
        end
    end
end

# Returns the miter and its input names, first in the order of `pa` and then in
# the order of the miter. A combinational miter treats latches as ports. Works on copies because ABC reorders ports in place.
function build_miter(pa::Ptr0, pb::Ptr0, match::Symbol, combinational::Bool)
    inputs, outputs = combinational ? (:cis, :cos) : (:pis, :pos)
    prepare = match === :order ? ntk_strash : ntk_dup
    ca, cb = prepare(pa), prepare(pb)
    try
        if match === :order
            ntk_short_names(ca)
            ntk_short_names(cb)
        end
        ordered = object_names(getfield(header(ca), inputs))
        if match === :name
            for (field, what) in ((inputs, "inputs"), (outputs, "outputs"))
                na, nb = (object_names(getfield(header(c), field)) for c in (ca, cb))
                Set(na) == Set(nb) || throw(ArgumentError(
                    "networks have different names for their $what or latches; " *
                    "use match=:order to pair them by position"))
            end
        end
        miter = ntk_miter(ca, cb, combinational)
        miter == C_NULL && throw(ABCError("could not combine the networks", ""))
        return miter, ordered, object_names(header(miter).pis)
    finally
        ntk_delete(ca)
        ntk_delete(cb)
    end
end

# Consumes `miter`. Returns :proved, :undecided, or falsifying input values.
function prove_miter(frame::Ptr0, miter::Ptr0, conflicts)
    ninputs = vec_length(header(miter).pis)
    constant = ntk_miter_constant(miter)
    if constant != -1
        ntk_delete(miter)
        return constant == 1 ? :proved : falses(ninputs)  # differs for any input
    end
    frame_clear(frame)
    frame_replace(frame, miter)
    try
        # The rounds before the final proof have growing limits of their own.
        limits = conflicts === nothing ? "" : " -N 2 -M $conflicts"
        output = execute_checked(frame, "iprove" * limits)
        occursin("ERROR", output) && throw(ABCError("invalid counterexample", output))
        status = frame_status(frame)
        status == 1 && return :proved
        status == -1 && return :undecided
        cex = frame_cex(frame)
        (status == 0 && cex != C_NULL) ||
            throw(ABCError("the prover returned no usable result", output))
        return cex_values(cex, ninputs)
    finally
        frame_clear(frame)
    end
end

function cex_values(cex::Ptr0, ninputs)
    h, bit = open_cex(cex)
    (h.nregs == 0 && h.npis == ninputs) || throw(ABCError("unexpected counterexample", ""))
    return [bit(i) for i in 0:ninputs-1]
end

# The header, and a function reading the zero-based bit `i`. The bits hold the
# initial latch values, then the inputs of each time frame.
function open_cex(cex::Ptr0)
    words = Ptr{UInt32}(cex + sizeof(CexHeader))
    bit(i) = (unsafe_load(words, i >> 5 + 1) >> (i & 31)) & 1 == 1
    return unsafe_load(Ptr{CexHeader}(cex)), bit
end

"""
    simulate(ntk, inputs) -> Vector{Bool}

Output values of a combinational network for `inputs`, given in the order of
[`input_names`](@ref). Outputs follow [`output_names`](@ref).
"""
function simulate(ntk::Network, inputs::AbstractVector{Bool})
    with_network(ntk) do _, ptr
        require_no_black_boxes(ptr)
        h = header(ptr)
        count_objects(h, OBJ_LATCH) == 0 ||
            throw(ArgumentError("a network with latches needs a vector of input values per cycle"))
        return simulate_step(ptr, h, inputs)
    end
end

# Values of the outputs, then of the latch inputs. The arguments hold the values
# of the inputs and of the latch outputs.
function simulate_step(ptr::Ptr0, h::NtkHeader, inputs, state=Bool[])
    length(inputs) == vec_length(h.pis) || throw(DimensionMismatch(
        "network has $(vec_length(h.pis)) inputs, got $(length(inputs)) values"))
    values = ntk_simulate(ptr, Cint[inputs; state])
    result = [unsafe_load(values, i) != 0 for i in 1:vec_length(h.cos)]
    Libc.free(values)
    return result
end
