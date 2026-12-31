counter = read_network(save("counter.blif", COUNTER_BLIF))
load(name; kw...) = read_network(save(name, counter_blif(4; kw...)))
reaches5 = load("reaches5.blif"; target=5)
safe = load("safe.blif"; target=12, limit=9)
ones = load("ones.blif"; target=5, init="1100")       # starts at 3
unknown = load("unknown.blif"; target=5, init="3030")
unsafe_unknown = load("unsafe.blif"; target=12, limit=9, init="0033")

# Whether the trace really ends with its output at 1.
valid(ntk, trace) =
    last(replay(ntk, trace))[findfirst(==(trace.output), output_names(ntk))]

@testset "simulation" begin
    out = simulate(counter, [[true], [true], [false], [true], [true]])
    @test number.(out) == [0, 1, 2, 2, 3]
    @test number.(simulate(counter, [[true], [true]]; initial=[true, true])) == [3, 0]
    @test_throws DimensionMismatch simulate(counter, [[true]]; initial=[true])
    @test_throws DimensionMismatch simulate(counter, [[true, false]])
    @test_throws ArgumentError simulate(unknown, [[true]])
end

@testset "initial state" begin
    @test initial_state(counter) == ["q0" => false, "q1" => false]
    @test last.(initial_state(ones)) == [true, true, false, false]
    @test isequal(last.(initial_state(unknown)), [missing, false, missing, false])
    @test isequal(last.(initial_state(strash(unknown))), [missing, false, missing, false])
    @test all(!, last.(initial_state(zero_init(unknown))))
    @test isproved(dsec(ones, zero_init(ones)))  # inverting latches is harmless
    @test isempty(initial_state(ADDER))
end

@testset "bmc" begin
    @test bmc(reaches5, 5).status == :undecided  # needs 6 cycles
    r = bmc(reaches5, 6)
    @test r.status == :falsified && r.trace.output == "bad"
    @test length(r.trace.inputs) == 6
    @test all(step -> step[1] == ("en" => true), r.trace.inputs[1:5])
    @test valid(reaches5, r.trace)
    @test length(bmc(ones, 10).trace.inputs) == 3  # from 3 to 5
    @test bmc(safe, 40).status in (:undecided, :proved)
    @test_throws ArgumentError bmc(ADDER, 5)
    @test_throws ArgumentError bmc(safe, 0)
    @test_throws ArgumentError bmc(safe, 5; timeout=0)
end

@testset "pdr" begin
    @test isproved(pdr(safe))
    @test isproved(pdr(safe; timeout=nothing))
    for ntk in (reaches5, ones, ADDER)  # ADDER is combinational
        r = pdr(ntk)
        @test r.status == :falsified
        @test valid(ntk, r.trace)
    end
    never = save("never.blif", ".model n\n.inputs a\n.outputs y\n.names a b\n0 1\n.names a b y\n11 1\n.end\n")
    @test isproved(pdr(read_network(never)))
end

@testset "undefined initial values are not assumed to be 0" begin
    # From 0 this design is safe, but the unknown start can be the bad state.
    @test isproved(pdr(zero_init(unsafe_unknown)))
    for r in (pdr(unsafe_unknown), bmc(unsafe_unknown, 3))
        @test r.status == :falsified
        @test last.(r.trace.initial_state) == [false, false, true, true]
        @test valid(unsafe_unknown, r.trace)
    end
    r = bmc(unknown, 1)  # may start at 5
    @test last.(r.trace.initial_state) == [true, false, true, false]
    for f in (scleanup, scorr, retime, n -> dsec(n, n))
        @test_throws ArgumentError f(unknown)
    end
end

@testset "$name preserves behaviour" for (name, f) in (
        "scleanup" => scleanup, "scorr" => scorr, "scorr, 2 frames" => n -> scorr(n; frames=2),
        "retime" => retime)
    for ntk in (counter, reaches5, safe, ones)
        result = f(ntk)
        @test kind(result) == :aig
        @test isproved(dsec(ntk, result))
        steps = [[rand(Bool)] for _ in 1:50]
        @test simulate(ntk, steps) == simulate(result, steps)
    end
    @test isproved(cec(ADDER, f(ADDER)))
end

@testset "synthesis removes redundant latches" begin
    twin = read_network(save("twin.blif", """
        .model t
        .inputs a
        .outputs y
        .latch a p 0
        .latch a q 0
        .latch k s 0
        .names s k
        1 1
        .names p q s y
        1-- 1
        -1- 1
        --1 1
        .end
        """))
    @test stats(twin).latches == 3
    for f in (scleanup, scorr)
        @test stats(f(twin)).latches == 1
        @test isproved(dsec(twin, f(twin)))
    end
    pipe = read_network(save("pipe.blif", """
        .model p
        .inputs a b
        .outputs y
        .latch a p 0
        .latch b q 1
        .names p q y
        11 1
        .end
        """))
    @test stats(retime(pipe)).latches == 1
    @test isproved(dsec(pipe, retime(pipe)))
    @test_throws ArgumentError scorr(pipe; frames=0)
end

@testset "dsec finds differences, match=$m" for m in (:name, :order)
    reaches6 = load("reaches6.blif"; target=6)
    r = dsec(reaches5, reaches6; match=m)
    @test r.status == :falsified
    @test last(replay(reaches5, r.trace)) != last(replay(reaches6, r.trace))
    late = load("late.blif"; target=5, init="1000")
    @test dsec(reaches5, late; match=m).status == :falsified
end

@testset "limits" begin
    a, b = (read_network(save("mult$s.blif", multiplier_blif(9; swapped=s))) for s in (false, true))
    @test dsec(a, b; timeout=1).status == :undecided
    @test cec(a, b; conflicts=100).status == :undecided
    c, d = (read_network(save("small$s.blif", multiplier_blif(3; swapped=s))) for s in (false, true))
    @test isproved(dsec(c, d)) && isproved(cec(c, d; conflicts=10000))
    @test_throws ArgumentError cec(c, d; conflicts=0)
end

@testset "dsec with several inputs" begin
    # Adders with a registered top bit, one with a bug and its inputs reversed.
    registered(name; kw...) = read_network(save(name, replace(adder_blif(4; kw...),
        r"\.outputs .*" => ".outputs r\n.latch s3 r 0")))
    good, bad = registered("good.blif"), registered("bad.blif"; bug=true, reversed=true)
    @test isproved(dsec(good, registered("back.blif"; reversed=true)))
    r = dsec(good, bad)
    @test r.status == :falsified && r.trace.output == "r"
    @test first.(r.trace.inputs[1]) == input_names(good)
    @test last(replay(good, r.trace)) != last(replay(bad, r.trace))
    @test dsec(ADDER, buggy_adder()).trace.output == "s7"  # no latches
    @test_throws ArgumentError dsec(good, counter)
end
