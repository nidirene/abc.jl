@test_throws ABCError run_command("nosuchcommand")
@test_throws ABCError run_command(ADDER, "nosuchcommand")
err = try run_command("nosuchcommand") catch e; e end
@test occursin("unknown command", sprint(showerror, err))

@test isproved(cec(ADDER, run_command(ADDER, "strash; resyn2; if -K 6")))  # alias
run_command("read_blif \"$(joinpath(DIR, "adder.blif"))\"; strash")
@test stats(current_network()) == stats(strash(ADDER))
strash(ADDER)
@test_throws ArgumentError current_network()

@testset "leaves no files behind" begin
    mktempdir() do dir
        cd(dir) do
            read_network(joinpath(DIR, "adder.blif"))
            run_command(ADDER, "strash; balance")
        end
        @test isempty(readdir(dir))
    end
end

@testset "verdicts do not leak into later operations" begin
    @test isproved(cec(ADDER, balance(ADDER)))
    @test LogicSynthesis.with_abc(LogicSynthesis.frame_status) == -1
end

@testset "concurrent use and garbage collection" begin
    results = fetch.([Threads.@spawn begin
        for _ in 1:10
            rewrite(balance(ADDER))
            GC.gc(false)
        end
        isproved(cec(ADDER, balance(ADDER)))
    end for _ in 1:4])
    @test all(results)
    GC.gc()
    strash(ADDER)
    @test isempty(LogicSynthesis.PENDING)
end
