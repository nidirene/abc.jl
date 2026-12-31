# Circuits built and inspected in Julia. They are exchanged with ABC as binary
# AIGER, which keeps names and initial values and needs no ABC data structures.
#
# A literal is `2id + inverted`, where node 0 is the constant false, as in AIGER.
# Unlike AIGER, ids follow creation order, so writing renumbers them.

struct LatchData
    name::String
    id::Int
    init::Union{Bool,Missing}
end

"""
    Circuit(name="circuit")

An And-Inverter Graph built in Julia. Add ports with [`input!`](@ref),
[`latch!`](@ref) and [`output!`](@ref), and combine [`Signal`](@ref)s with `&`,
`|`, `⊻`, `!` and [`mux`](@ref). Structurally identical gates are shared.
`Network(circuit)` hands it to ABC.

```julia
c = Circuit("half_adder")
a, b = input!(c, "a"), input!(c, "b")
output!(c, "sum", a ⊻ b)
output!(c, "carry", a & b)
ntk = Network(c)
```

    Circuit(ntk::Network)

Copy a network into Julia to inspect it with [`inputs`](@ref),
[`latches`](@ref), [`gates`](@ref) and [`outputs`](@ref), or to extend it.
Networks that are not AIGs are converted first.
"""
mutable struct Circuit
    name::String
    fanins::Vector{NTuple{2,Int}}  # by node id; (-1, -1) for inputs and latches
    inputs::Vector{Pair{String,Int}}
    latches::Vector{LatchData}
    next::Dict{Int,Int}            # latch id => literal of its next value
    outputs::Vector{Pair{String,Int}}
    shared::Dict{NTuple{2,Int},Int}
    sources::Dict{String,Int}      # names of inputs and latches => literal
    sinks::Dict{String,Int}        # names of outputs => literal

    function Circuit(name::AbstractString="circuit")
        check_name(name)
        new(name, [], [], [], Dict(), [], Dict(), Dict(), Dict())
    end
end

"""
    Signal

A Boolean signal in a [`Circuit`](@ref): a node, possibly inverted. `Bool` values
can be mixed in, as in `a & true`.
"""
struct Signal
    circuit::Circuit
    literal::Int
end

"""
    nodeid(signal) -> Int

Number of the node that drives a signal, ignoring inversion. The constant is 0.
"""
nodeid(s::Signal) = s.literal >> 1

"""
    isinverted(signal) -> Bool

Whether the signal is the inverse of its node. Constant true is inverted false.
"""
isinverted(s::Signal) = isodd(s.literal)

Base.show(io::IO, s::Signal) =
    nodeid(s) == 0 ? print(io, "Signal(", isinverted(s), ")") :
    print(io, "Signal(", isinverted(s) ? "!" : "", nodeid(s), ")")
Base.show(io::IO, c::Circuit) =
    print(io, "Circuit(", repr(c.name), ": ", length(c.inputs), " inputs, ",
          length(c.outputs), " outputs, ", length(c.latches), " latches, ",
          length(c.shared), " gates)")
Base.broadcastable(s::Signal) = Ref(s)

# Characters that would change the meaning of a name in one of the file formats.
function check_name(name)
    isempty(name) && throw(ArgumentError("a name must not be empty"))
    any(ch -> isspace(ch) || iscntrl(ch) || ch in "#=\\\"", name) && throw(ArgumentError(
        "a name must not contain spaces, #, =, \\ or quotes: $(repr(name))"))
end

function add_node!(c::Circuit, fanins)
    push!(c.fanins, fanins)
    return 2 * length(c.fanins)
end

function add_source!(c::Circuit, name)
    check_name(name)
    (haskey(c.sources, name) || haskey(c.sinks, name)) &&
        throw(ArgumentError("the name $(repr(name)) is already used"))
    return c.sources[name] = add_node!(c, (-1, -1))
end

"""
    input!(circuit, name) -> Signal
"""
function input!(c::Circuit, name::AbstractString)
    literal = add_source!(c, name)
    push!(c.inputs, name => literal >> 1)
    return Signal(c, literal)
end

"""
    latch!(circuit, name; init=false) -> Signal

Add a latch and return its output. `init` is its value in the first cycle, or
`missing` if undefined. Set what it stores with [`next!`](@ref).
"""
function latch!(c::Circuit, name::AbstractString; init::Union{Bool,Missing}=false)
    literal = add_source!(c, name)
    push!(c.latches, LatchData(name, literal >> 1, init))
    return Signal(c, literal)
end

"""
    next!(latch, value)

Set the value that a latch, as returned by [`latch!`](@ref), takes in the next
cycle. Calling it again replaces the value.
"""
function next!(latch::Signal, value::Union{Signal,Bool})
    c, id = latch.circuit, nodeid(latch)
    !isinverted(latch) && any(l -> l.id == id, c.latches) ||
        throw(ArgumentError("the first argument must be the output of a latch"))
    c.next[id] = literal_in(c, value)
    return nothing
end

"""
    output!(circuit, name, signal)

Add an output. It may share its name with an input or latch only if it is
exactly that signal, because file formats treat equal names as one wire.
"""
function output!(c::Circuit, name::AbstractString, value::Union{Signal,Bool})
    check_name(name)
    literal = literal_in(c, value)
    haskey(c.sinks, name) && throw(ArgumentError("the name $(repr(name)) is already used"))
    get(c.sources, name, literal) == literal || throw(ArgumentError(
        "the name $(repr(name)) already belongs to a different signal"))
    c.sinks[name] = literal
    push!(c.outputs, name => literal)
    return nothing
end

literal_in(::Circuit, value::Bool) = Int(value)
function literal_in(c::Circuit, s::Signal)
    s.circuit === c || throw(ArgumentError("signals belong to different circuits"))
    return s.literal
end

function Base.:&(a::Signal, b::Signal)
    c = a.circuit
    x, y = minmax(a.literal, literal_in(c, b))
    x == 0 && return Signal(c, 0)
    (x == 1 || x == y) && return Signal(c, y)
    x ⊻ y == 1 && return Signal(c, 0)
    return Signal(c, get!(() -> add_node!(c, (x, y)), c.shared, (x, y)))
end

Base.:!(a::Signal) = Signal(a.circuit, a.literal ⊻ 1)
Base.:~(a::Signal) = !a
Base.:|(a::Signal, b::Signal) = !(!a & !b)
Base.xor(a::Signal, b::Signal) = (a & !b) | (!a & b)
for op in (:&, :|, :xor)
    @eval Base.$op(a::Signal, b::Bool) = $op(a, Signal(a.circuit, b))
    @eval Base.$op(a::Bool, b::Signal) = $op(Signal(b.circuit, a), b)
end

"""
    mux(select, a, b) -> Signal

`a` if `select` is 1, otherwise `b`.
"""
mux(select::Signal, a::Union{Signal,Bool}, b::Union{Signal,Bool}) =
    (select & a) | (!select & b)

"""
    inputs(circuit) -> Vector{Pair{String,Signal}}
"""
inputs(c::Circuit) = [name => Signal(c, 2id) for (name, id) in c.inputs]

"""
    outputs(circuit) -> Vector{Pair{String,Signal}}
"""
outputs(c::Circuit) = [name => Signal(c, literal) for (name, literal) in c.outputs]

"""
    latches(circuit) -> Vector

The latches as named tuples `(name, init, output, next)`. `next` is `nothing`
until [`next!`](@ref) is called.
"""
latches(c::Circuit) =
    [(name=l.name, init=l.init, output=Signal(c, 2l.id),
      next=haskey(c.next, l.id) ? Signal(c, c.next[l.id]) : nothing) for l in c.latches]

"""
    gates(circuit) -> Vector

The AND gates as named tuples `(output, inputs)`, where `inputs` holds two
signals. Each gate comes after the gates it depends on.
"""
gates(c::Circuit) =
    [(output=Signal(c, 2id), inputs=(Signal(c, x), Signal(c, y)))
     for (id, (x, y)) in enumerate(c.fanins) if x >= 0]

"""
    Network(circuit) -> Network

Copy a [`Circuit`](@ref) into ABC. Gates that drive nothing are dropped.
"""
function Network(c::Circuit)
    for l in c.latches
        haskey(c.next, l.id) ||
            throw(ArgumentError("latch $(repr(l.name)) has no next value; call next!"))
        # ABC gives this name to the latch's input.
        reserved = l.name * "_in"
        (haskey(c.sources, reserved) || haskey(c.sinks, reserved)) && throw(ArgumentError(
            "$(repr(reserved)) clashes with latch $(repr(l.name)) in ABC; rename one of them"))
    end
    mktempdir() do dir
        path = joinpath(dir, "circuit.aig")
        open(io -> write_aiger(io, c), path, "w")
        ntk = read_network(path; check=false)
        with_network((_, ptr) -> ntk_rename(ptr, c.name), ntk)
        return ntk
    end
end

function Circuit(ntk::Network)
    mktempdir() do dir
        path = joinpath(dir, "circuit.aig")
        write_network(path, ntk)
        parse_aiger(read(path))
    end
end

function write_aiger(io::IO, c::Circuit)
    number = zeros(Int, length(c.fanins))  # node id => AIGER variable
    ordered = Iterators.flatten((last.(c.inputs), (l.id for l in c.latches),
                                 (id for (id, f) in enumerate(c.fanins) if f[1] >= 0)))
    foreach(((n, id),) -> number[id] = n, enumerate(ordered))
    convert(literal) = literal < 2 ? literal : 2 * number[literal>>1] + (literal & 1)

    ngates = length(c.shared)
    println(io, join(("aig", length(c.fanins), length(c.inputs), length(c.latches),
                      length(c.outputs), ngates), " "))
    for l in c.latches
        # AIGER marks an undefined initial value with the latch's own literal.
        init = ismissing(l.init) ? convert(2l.id) : Int(l.init)
        println(io, convert(c.next[l.id]), " ", init)
    end
    foreach(o -> println(io, convert(last(o))), c.outputs)
    for (id, fanins) in enumerate(c.fanins)
        fanins[1] < 0 && continue
        low, high = minmax(convert(fanins[1]), convert(fanins[2]))
        write_delta(io, 2 * number[id] - high)
        write_delta(io, high - low)
    end
    foreach(((i, p),) -> println(io, "i", i - 1, " ", first(p)), enumerate(c.inputs))
    foreach(((i, l),) -> println(io, "l", i - 1, " ", l.name), enumerate(c.latches))
    foreach(((i, p),) -> println(io, "o", i - 1, " ", first(p)), enumerate(c.outputs))
    println(io, "c\n", c.name)
end

function write_delta(io::IO, delta)
    while delta >= 0x80
        write(io, UInt8(delta & 0x7f | 0x80))
        delta >>= 7
    end
    write(io, UInt8(delta))
end

function read_delta(io::IO)
    delta = shift = 0
    while true
        byte = read(io, UInt8)
        delta |= Int(byte & 0x7f) << shift
        byte < 0x80 && return delta
        shift += 7
    end
end

# Reads what ABC writes. Node ids equal AIGER variables. Names are not checked,
# as they come from ABC.
function parse_aiger(data::Vector{UInt8})
    io = IOBuffer(data)
    numbers() = parse.(Int, split(readline(io)))
    fields = parse.(Int, split(readline(io))[2:end])
    _, ninputs, nlatches, noutputs, ngates = fields
    # With undefined or nonzero initial values, ABC lists outputs as "bad" states.
    noutputs += sum(fields[6:end]; init=0)
    sum(fields[7:end]; init=0) == 0 ||
        throw(ArgumentError("networks with constraints are not supported"))

    states = [numbers() for _ in 1:nlatches]
    drivers = [only(numbers()) for _ in 1:noutputs]
    c = Circuit()
    append!(c.fanins, fill((-1, -1), ninputs + nlatches))
    for _ in 1:ngates
        high = 2 * (length(c.fanins) + 1) - read_delta(io)
        low = high - read_delta(io)
        c.shared[(low, high)] = add_node!(c, (low, high)) # returns the new literal
    end

    names = Dict{String,String}()
    while !eof(io)
        line = readline(io)
        if line == "c"  # comments: ABC puts the network's name first
            name = basename(first(split(readline(io), '\0')))
            isempty(name) || (c.name = name)
            break
        end
        key, name = split(line, ' '; limit=2)
        names[replace(key, r"^b" => "o")] = name
    end

    for i in 1:ninputs
        name = names["i$(i-1)"]
        push!(c.inputs, name => i)
        c.sources[name] = 2i
    end
    for (i, state) in enumerate(states)
        id, name = ninputs + i, names["l$(i-1)"]
        init = length(state) == 1 || state[2] == 0 ? false : state[2] == 1 ? true : missing
        push!(c.latches, LatchData(name, id, init))
        c.sources[name] = 2id
        c.next[id] = state[1]
    end
    for (i, literal) in enumerate(drivers)
        name = names["o$(i-1)"]
        push!(c.outputs, name => literal)
        c.sinks[name] = literal
    end
    return c
end
