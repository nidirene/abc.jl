using Random

# Evaluates a circuit through its public accessors, without ABC.
function evaluate(c::Circuit, steps, state)
    value(v, s) = v[nodeid(s)] ⊻ isinverted(s)
    return map(steps) do step
        v = Dict{Int,Bool}(0 => false)
        foreach(((p, x),) -> v[nodeid(last(p))] = x, zip(inputs(c), step))
        foreach(((l, x),) -> v[nodeid(l.output)] = x, zip(latches(c), state))
        foreach(g -> v[nodeid(g.output)] = value(v, g.inputs[1]) & value(v, g.inputs[2]), gates(c))
        state = Bool[value(v, l.next) for l in latches(c)]
        Bool[value(v, s) for (_, s) in outputs(c)]
    end
end

# A random circuit and an equivalent plain Julia function of (inputs, state).
function random_circuit(rng; ninputs=4, nlatches=3, nops=25)
    c = Circuit("random")
    signals = Any[true, false]
    functions = Function[(_, _) -> true, (_, _) -> false]
    for i in 1:ninputs
        push!(signals, input!(c, "in[$i]"))
        push!(functions, (x, _) -> x[i])
    end
    regs = map(1:nlatches) do i
        q = latch!(c, "reg$i"; init=rand(rng, [false, true, missing]))
        push!(signals, q)
        push!(functions, (_, s) -> s[i])
        q
    end
    for _ in 1:nops
        i, j, k = rand(rng, eachindex(signals), 3)
        x, y, z, f, g, h = signals[i], signals[j], signals[k], functions[i], functions[j], functions[k]
        op = rand(rng, 1:5)
        op == 5 && !(x isa Signal) && continue
        push!(signals, op == 1 ? x & y : op == 2 ? x | y : op == 3 ? x ⊻ y : op == 4 ? !x : mux(x, y, z))
        push!(functions, op == 1 ? (a, s) -> f(a, s) & g(a, s) : op == 2 ? (a, s) -> f(a, s) | g(a, s) :
                         op == 3 ? (a, s) -> f(a, s) ⊻ g(a, s) : op == 4 ? (a, s) -> !f(a, s) :
                         (a, s) -> f(a, s) ? g(a, s) : h(a, s))
    end
    nexts = rand(rng, eachindex(signals), nlatches)
    outs = rand(rng, eachindex(signals), 3)
    foreach((q, n) -> next!(q, signals[n]), regs, nexts)
    foreach(i -> output!(c, "out$i", signals[outs[i]]), 1:3)
    function model(steps, state)
        map(steps) do x
            result = Bool[functions[o](x, state) for o in outs]
            state = Bool[functions[n](x, state) for n in nexts]
            result
        end
    end
    return c, model
end

@testset "building an adder" begin
    c = Circuit("adder")
    a, b = [input!(c, "a$i") for i in 0:7], [input!(c, "b$i") for i in 0:7]
    carry = false
    for i in 1:8
        output!(c, "s$(i-1)", a[i] ⊻ b[i] ⊻ carry)
        carry = (a[i] & b[i]) | (carry & (a[i] ⊻ b[i]))
    end
    output!(c, "cout", carry)
    ntk = Network(c)
    @test isproved(cec(ADDER, ntk))
    @test input_names(ntk) == input_names(ADDER)
    @test output_names(ntk) == output_names(ADDER)
    @test stats(ntk).nodes == length(gates(c))
    @test occursin("16 inputs, 9 outputs, 0 latches", repr(c))
    path = joinpath(DIR, "built.v")
    write_network(path, ntk)
    @test occursin("module adder", read(path, String))
    @test Circuit(ntk).name == "adder"
end

@testset "simplification and sharing" begin
    c = Circuit()
    a, b = input!(c, "a"), input!(c, "b")
    @test a & a === a && a & true === a && true & a === a
    @test nodeid(a & !a) == nodeid(a & false) == 0
    @test a | true === !(a & false) && isinverted(a | true)
    @test a & b === b & a && !!a === a && ~a === !a
    @test a ⊻ false === a && a ⊻ true === !a
    @test length(gates(c)) == 1
    @test repr(a & false) == "Signal(false)" && repr(!a) == "Signal(!1)"
    @test [a, b] .& a == [a, a & b]
end

@testset "latches" begin
    c = Circuit()
    en = input!(c, "en")
    q0, q1 = latch!(c, "q0"), latch!(c, "q1")
    next!(q0, true)  # replaced below
    next!(q0, q0 ⊻ en)
    @test latches(c)[2].next === nothing
    @test_throws ArgumentError Network(c)  # q1 has no next value
    next!(q1, q1 ⊻ (q0 & en))
    output!(c, "o0", q0)
    output!(c, "o1", q1)
    counter = read_network(save("counter.blif", COUNTER_BLIF))
    @test isproved(dsec(counter, Network(c)))
    @test_throws ArgumentError next!(en, q0)
    @test_throws ArgumentError next!(!q0, q0)

    d = Circuit()
    for (name, init) in ("z" => false, "o" => true, "u" => missing)
        q = latch!(d, name; init)
        next!(q, q)
        output!(d, name, q)  # an output may repeat the name of its own signal
    end
    ntk = Network(d)
    @test isequal(initial_state(ntk), ["z" => false, "o" => true, "u" => missing])
    @test isequal([l.init for l in latches(Circuit(ntk))], [false, true, missing])
end

@testset "names" begin
    c = Circuit()
    a = input!(c, "a")
    for bad in ("", "a b", "x#", "x=y", "x\\y", "tab\t", "a")
        @test_throws ArgumentError input!(c, bad)
    end
    @test_throws ArgumentError Circuit("two words")
    @test_throws ArgumentError output!(c, "a", !a)
    output!(c, "a", a)
    @test_throws ArgumentError output!(c, "a", a)
    output!(c, "y", !a)
    @test_throws ArgumentError input!(c, "y")
    @test_throws ArgumentError a & input!(Circuit(), "a")
    # Names that ABC derives for latches itself, and awkward but legal ones.
    q = latch!(c, "q")
    next!(q, a & input!(c, "qL"))
    output!(c, "é[3].\$x", q)
    output!(c, "n"^300, q)
    ntk = Network(c)
    @test input_names(ntk) == ["a", "qL"]
    @test output_names(ntk) == ["a", "y", "é[3].\$x", "n"^300]
    @test first.(initial_state(ntk)) == ["q"]
    path = joinpath(DIR, "names.aig")
    write_network(path, ntk)
    @test isproved(dsec(ntk, read_network(path)))
    input!(c, "q_in")  # ABC's own name for the input of latch q
    @test_throws ArgumentError Network(c)
end

@testset "inspecting networks" begin
    for ntk in (ADDER, strash(ADDER), map_lut(ADDER, 4))
        c = Circuit(ntk)
        @test first.(inputs(c)) == input_names(ntk)
        @test first.(outputs(c)) == output_names(ntk)
        @test length(gates(c)) == stats(strash(ntk)).nodes
        @test isproved(cec(ntk, Network(c)))
        known = Set(nodeid(s) for (_, s) in inputs(c))
        @test all(gates(c)) do g  # in dependency order
            ok = all(s -> nodeid(s) in known, g.inputs)
            push!(known, nodeid(g.output))
            ok
        end
    end
    # An imported circuit can be extended.
    c = Circuit(ADDER)
    sum = Dict(outputs(c))
    output!(c, "zero", !reduce(|, [sum["s$i"] for i in 0:7]))
    out = simulate(Network(c), [bits(100, 8); bits(156, 8)])
    @test last(out) && number(out[1:9]) == 256
    @test_throws ArgumentError input!(c, "a0")
end

@testset "empty and constant circuits" begin
    c = Circuit()
    input!(c, "unused")
    output!(c, "one", true)
    output!(c, "nil", false)
    ntk = Network(c)
    @test simulate(ntk, [false]) == [true, false]
    @test simulate(Network(Circuit(ntk)), [true]) == [true, false]
end

@testset "random circuits agree with Julia" begin
    rng = Xoshiro(1)
    for _ in 1:60
        c, model = random_circuit(rng)
        steps = [rand(rng, Bool, 4) for _ in 1:20]
        state = rand(rng, Bool, 3)
        expected = model(steps, state)
        ntk = Network(c)
        back = Circuit(ntk)
        @test evaluate(c, steps, state) == expected
        @test simulate(ntk, steps; initial=state) == expected
        @test evaluate(back, steps, state) == expected
        @test simulate(rewrite(balance(ntk)), steps; initial=state) == expected
        @test isequal([l.init for l in latches(back)], [l.init for l in latches(c)])
    end
end
