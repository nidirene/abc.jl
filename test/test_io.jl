s = stats(ADDER)
@test (s.inputs, s.outputs, s.latches, s.kind) == (16, 9, 0, :logic)
@test s.area === nothing && s.delay === nothing
@test input_names(ADDER) == [["a$i" for i in 0:7]; ["b$i" for i in 0:7]]
@test output_names(ADDER) == [["s$i" for i in 0:7]; "cout"]
@test occursin("16 inputs, 9 outputs", repr(ADDER))

@testset "round trip $ext" for ext in (".aig", ".blif", ".v", ".bench", ".eqn")
    path = joinpath(DIR, "out" * ext)
    @test write_network(path, ADDER) == path
    @test isproved(cec(ADDER, read_network(path)))
end

@testset "AIGER files are named after the file" begin
    write_network(joinpath(DIR, "my_adder.aig"), ADDER)
    write_network(joinpath(DIR, "named.v"), read_network(joinpath(DIR, "my_adder.aig")))
    @test occursin("module my_adder", read(joinpath(DIR, "named.v"), String))
end

@testset "PLA" begin
    path = save("and.pla", ".i 2\n.o 1\n11 1\n.e\n")
    @test simulate(read_network(path), [true, true]) == [true]
    before = save("keep.pla", "keep me")
    @test_throws ABCError write_network(before, ADDER)  # too many levels
    @test read(before, String) == "keep me"
end

@testset "unusual paths: $name" for name in ("with space", "semi;colon#hash", "it's \"q\"", "a>b\\c", "é")
    dir = mkpath(joinpath(DIR, name))
    path = joinpath(dir, "x y.blif")
    write_network(path, ADDER)
    @test isproved(cec(ADDER, read_network(path)))
end

@testset "errors" begin
    @test_throws ArgumentError read_network(joinpath(DIR, "missing.blif"))
    @test_throws ArgumentError read_network(save("x.txt", "hello"))
    @test_throws ArgumentError read_network(save("fake.aig", "not an aiger file"))
    @test_throws ABCError read_network(save("loop.blif", ".model c\n.inputs a\n.outputs y\n.names a y y\n11 1\n.end\n"))
    # These two make ABC abort.
    @test_throws ABCError read_network(save("garbage.blif", "hello world\n"))
    @test_throws ABCError read_network(save("truncated.aig", "aig 5 2 0 1 3\n"))
    undriven = save("undriven.blif", ".model x\n.inputs a\n.outputs y\n.names a b y\n11 1\n.end\n")
    @test_logs (:warn, r"ABC warned") read_network(undriven)
    @test isproved(cec(ADDER, read_network(joinpath(DIR, "adder.blif"); check=false)))
    @test_throws ArgumentError write_network(joinpath(DIR, "x.txt"), ADDER)
    @test_throws SystemError write_network(joinpath(DIR, "nodir", "x.blif"), ADDER)
end
