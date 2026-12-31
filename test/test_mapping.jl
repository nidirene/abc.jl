@testset "LUTs, k=$k" for k in (2, 4, 6)
    lut = map_lut(ADDER, k)
    @test kind(lut) == :logic
    @test isproved(cec(ADDER, lut))
    @test isproved(cec(ADDER, map_lut(ADDER, k; area=true)))
end
@test stats(map_lut(ADDER, 6)).nodes < stats(map_lut(ADDER, 2)).nodes
@test_throws ArgumentError map_lut(ADDER, 1)
@test_throws ArgumentError map_lut(ADDER, 17)

@test_throws ArgumentError map_cells(ADDER)  # nothing loaded yet
@test_throws ArgumentError load_library(joinpath(DIR, "missing.lib"))
@test_throws ABCError load_library(save("bad.lib", "library (x) { }"))
@test_throws ABCError load_library(save("bad.genlib", "nonsense"))

# Loads, but makes the mapper abort.
@test_throws ABCError load_library(save("two_points.lib", liberty(2)))
@test_throws ArgumentError map_cells(ADDER)  # failed loads leave nothing behind

@testset "$name" for (name, path) in ("genlib" => save("tiny.genlib", GENLIB),
                                      "liberty" => save("tiny lib.lib", liberty()))
    load_library(path)
    mapped = map_cells(ADDER)
    s = stats(mapped)
    @test s.kind == :mapped
    @test s.area > 0 && s.delay > 0
    @test isproved(cec(ADDER, mapped))
    small = map_cells(ADDER; area=true)
    @test stats(small).area <= s.area
    @test isproved(cec(mapped, small))
    write_network(joinpath(DIR, "mapped.v"), mapped)
    @test occursin(r"nand2"i, read(joinpath(DIR, "mapped.v"), String))
end

@testset "switching formats: $(join(order, " "))" for order in
        (("tiny lib.lib", "tiny.genlib"), ("tiny.genlib", "tiny lib.lib"))
    for file in order
        load_library(joinpath(DIR, file))
        first_map, second_map = map_cells(ADDER), map_cells(ADDER)
        @test isproved(cec(first_map, second_map))
        @test stats(first_map) == stats(second_map)
    end
end

@testset "replacing the library" begin
    load_library(joinpath(DIR, "tiny.genlib"))
    old, aig = map_cells(ADDER), strash(ADDER)
    load_library(joinpath(DIR, "tiny.genlib"))
    @test_throws ArgumentError stats(old)
    @test_throws ArgumentError cec(ADDER, old)
    @test occursin("replaced", repr(old))
    @test isproved(cec(aig, map_cells(aig)))
    fresh = map_cells(ADDER)
    run_command("read_genlib \"$(joinpath(DIR, "tiny.genlib"))\"")  # raw command
    @test_throws ArgumentError stats(fresh)
end
