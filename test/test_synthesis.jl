aig = strash(ADDER)
@test kind(aig) == :aig

@testset "simulation computes sums" begin
    for (x, y) in ((0, 0), (1, 1), (255, 1), (170, 85), (200, 100))
        @test number(simulate(ADDER, [bits(x, 8); bits(y, 8)])) == x + y
    end
    @test_throws DimensionMismatch simulate(ADDER, [true])
end

@testset "$name preserves function" for (name, f) in (
        "strash" => strash, "balance" => balance, "rewrite" => rewrite,
        "rewrite options" => n -> rewrite(n; preserve_levels=false, zero_cost=true),
        "refactor" => refactor,
        "refactor options" => n -> refactor(n; max_support=12, preserve_levels=false, zero_cost=true),
        "resub" => resub,
        "resub options" => n -> resub(n; max_cut=12, max_added=2, preserve_levels=false),
        "fraig" => fraig)
    for input in (ADDER, aig)
        before = stats(input)
        result = f(input)
        @test kind(result) == :aig
        @test isproved(cec(input, result))
        @test stats(input) == before
    end
end

opt = ADDER |> balance |> rewrite |> refactor |> resub |> balance
@test stats(opt).nodes < stats(aig).nodes

@testset "statistics match print_stats" begin
    counter = read_network(save("counter.blif", COUNTER_BLIF))
    for ntk in (aig, opt, strash(counter))
        write_network(joinpath(DIR, "ps.aig"), ntk)
        out = run_command("read \"$(joinpath(DIR, "ps.aig"))\"; print_stats")
        m = match(r"i/o =\s*(\d+)/\s*(\d+)\s+lat =\s*(\d+)\s+and =\s*(\d+)\s+lev =\s*(\d+)", out)
        s = stats(ntk)
        @test parse.(Int, m.captures) == [s.inputs, s.outputs, s.latches, s.nodes, s.levels]
    end
end

@test_throws ArgumentError refactor(ADDER; max_support=16)
@test_throws ArgumentError resub(ADDER; max_cut=3)
@test_throws ArgumentError resub(ADDER; max_added=4)
