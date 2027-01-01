# A circuit with latches that start at 0, at 1 and undefined. ABC's own commands
# lose or invert such values.
function mixed_latches()
    c = Circuit("mixed")
    x = [input!(c, "x$i") for i in 1:4]
    q = [latch!(c, "q$i"; init) for (i, init) in enumerate((false, true, missing))]
    next!(q[1], (x[1] & q[2]) ⊻ (x[2] | q[3]))
    next!(q[2], mux(x[3], q[1] ⊻ q[3], q[2] & x[4]))
    next!(q[3], (q[1] | q[2]) & !(x[1] & x[4]))
    output!(c, "y", (q[1] & q[2]) ⊻ q[3])
    output!(c, "z", mux(q[2], x[1] & q[3], x[2] ⊻ q[1]))
    return Network(c)
end

const MIXED = mixed_latches()
const STEPS = [Bool[(i * k) % 3 == 0 for k in 1:4] for i in 1:12]

function same_behaviour(a, b)
    isequal(initial_state(a), initial_state(b)) && output_names(a) == output_names(b) &&
        all(s -> simulate(a, STEPS; initial=bits(s, 3)) == simulate(b, STEPS; initial=bits(s, 3)), 0:7)
end

@testset "$name" for (name, f) in (
        "orchestrate" => orchestrate,
        "orchestrate with zero cost" => n -> orchestrate(n; zero_cost=true),
        "deepsyn" => n -> deepsyn(n; seconds=1),
        "deepsyn with a seed" => n -> deepsyn(n; seconds=0.5, seed=7))
    result = f(ADDER)
    @test kind(result) == :aig
    @test isproved(cec(ADDER, result))
    @test stats(result).nodes <= stats(strash(ADDER)).nodes
    @test same_behaviour(MIXED, f(MIXED))
end

@testset "high-effort LUT mapping, k=$k area=$area" for k in (3, 6, 9), area in (false, true)
    cost(s) = area ? (s.nodes, s.levels) : (s.levels, s.nodes)
    for ntk in (ADDER, MIXED)
        high = map_lut(ntk, k; area, effort=:high)
        @test kind(high) == :logic
        @test cost(stats(high)) <= cost(stats(map_lut(ntk, k; area)))
    end
    @test isproved(cec(ADDER, map_lut(ADDER, k; area, effort=:high)))
    @test same_behaviour(MIXED, map_lut(MIXED, k; area, effort=:high))
end

@testset "explore" begin
    found = explore(ADDER; iterations=40)
    @test all(c -> isproved(cec(ADDER, c.network)), found)
    @test all(c -> (c.size, c.depth) == (stats(c.network).nodes, stats(c.network).levels), found)
    @test issorted(found; by=c -> c.size) && issorted(found; by=c -> c.depth, rev=true)
    @test allunique(c.size for c in found)
    s = stats(strash(ADDER))
    @test any(c -> c.size <= s.nodes && c.depth <= s.levels, found)

    again = explore(ADDER; iterations=40)
    @test [(c.size, c.depth, c.recipe) for c in found] == [(c.size, c.depth, c.recipe) for c in again]
    for c in found
        @test stats(foldl(run_command, c.recipe; init=ADDER)) == stats(c.network)
    end

    luts = explore(ADDER; iterations=10, mapper=n -> map_lut(n, 4))
    @test all(c -> kind(c.network) == :logic && isproved(cec(ADDER, c.network)), luts)
    @test all(c -> same_behaviour(MIXED, c.network), explore(MIXED; iterations=10))
    @test only(explore(ADDER; iterations=0)).recipe == ["strash"]
    @test Set(reduce(vcat, [c.recipe for c in explore(ADDER; iterations=5, steps=["balance"])])) ⊆
          Set(["strash", "balance"])

    load_library(save("explore.genlib", GENLIB))
    cells = explore(ADDER; iterations=10, mapper=map_cells)
    @test all(c -> (c.size, c.depth) == (stats(c.network).area, stats(c.network).delay), cells)

    time = @elapsed explore(ADDER; seconds=0.5)
    @test 0.5 <= time < 5
end

@test_throws ArgumentError deepsyn(ADDER; seconds=0)
@test_throws ArgumentError deepsyn(ADDER; seed=101)
@test_throws ArgumentError map_lut(ADDER, 6; effort=:max)
@test_throws ArgumentError explore(ADDER; seconds=0)
@test_throws ArgumentError explore(ADDER; steps=String[])
@test_throws ArgumentError explore(ADDER; iterations=-1)
