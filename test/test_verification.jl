buggy = buggy_adder()
backwards = read_network(save("backwards.blif", adder_blif(8; reversed=true)))
values(cex) = last.(cex)

@test isproved(cec(ADDER, ADDER))
@test isproved(cec(ADDER, backwards))  # paired by name, not position
@test input_names(backwards) == reverse(input_names(ADDER))  # cec leaves inputs alone

@testset "counterexample is real, match=$m" for m in (:name, :order)
    r = cec(ADDER, buggy; match=m)
    @test r.status == :falsified && !isproved(r)
    @test first.(r.counterexample) == input_names(ADDER)
    @test simulate(ADDER, values(r.counterexample)) != simulate(buggy, values(r.counterexample))
end

@testset "counterexample with reordered inputs" begin
    r = cec(backwards, buggy)
    @test first.(r.counterexample) == input_names(backwards)
    @test simulate(backwards, values(r.counterexample)) !=
          simulate(buggy, reverse(values(r.counterexample)))
end

gate(name, inputs, output, rows) = read_network(save(name,
    ".model g\n.inputs $inputs\n.outputs $output\n.names $inputs $output\n$rows\n.end\n"))

@testset "naming" begin
    p, q = gate("p.blif", "a b", "y", "10 1"), gate("q.blif", "c d", "z", "10 1")
    @test_throws ArgumentError cec(p, q)
    @test isproved(cec(p, q; match=:order))
    @test cec(p, gate("r.blif", "c d", "z", "01 1"); match=:order).status == :falsified
    @test_throws ArgumentError cec(p, q; match=:other)
    @test_throws ArgumentError cec(p, ADDER)
end

@testset "outputs that always differ" begin
    p, n = gate("buf.blif", "a", "y", "1 1"), gate("not.blif", "a", "y", "0 1")
    r = cec(p, n)
    @test r.status == :falsified
    @test simulate(p, values(r.counterexample)) != simulate(n, values(r.counterexample))
end

@testset "sequential circuits" begin
    counter = read_network(save("counter.blif", COUNTER_BLIF))
    @test stats(counter).latches == 2
    @test isproved(cec(counter, counter |> balance |> rewrite))
    broken = read_network(save("broken.blif", replace(COUNTER_BLIF, "110 1" => "111 1")))
    r = cec(counter, broken)
    @test r.status == :falsified
    @test length(r.counterexample) == 3  # enable and two latches
    @test_throws ArgumentError simulate(counter, [true])
end
