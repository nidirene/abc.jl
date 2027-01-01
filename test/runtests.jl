using LogicSynthesis
using Test

include("circuits.jl")

const DIR = mktempdir()
save(name, text) = (path = joinpath(DIR, name); write(path, text); path)

const ADDER = read_network(save("adder.blif", adder_blif(8)))
buggy_adder() = read_network(save("buggy.blif", adder_blif(8; bug=true)))
bits(x, n) = [isodd(x >> i) for i in 0:n-1]
number(b) = sum(Int(v) << (i - 1) for (i, v) in enumerate(b))
kind(ntk) = stats(ntk).kind

@testset "LogicSynthesis" begin
    @testset "$f" for f in ("io", "synthesis", "mapping", "verification", "sequential", "circuit", "certificate",
                          "explore", "session")
        # `Pkg.test(test_args=["io"])` runs only the named files.
        (isempty(ARGS) || f in ARGS) && include("test_$f.jl")
    end
end
