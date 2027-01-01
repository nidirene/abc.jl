# A ring of latches through which a single token travels. The bad output says that
# two latches hold a token, which needs an invariant to rule out.
function token_ring(n; inits=[i == 1 for i in 1:n])
    c = Circuit("ring")
    go = input!(c, "go")
    q = [latch!(c, "q$i"; init=inits[i]) for i in 1:n]
    foreach(i -> next!(q[i], mux(go, q[mod1(i - 1, n)], q[i])), 1:n)
    output!(c, "two_tokens", reduce(|, q[i] & q[j] for i in 1:n for j in 1:i-1))
    return Network(c)
end

@testset "certificates are valid" begin
    ring = token_ring(5)
    result = pdr(ring)
    @test isproved(result)
    cert = result.certificate
    @test !isempty(cert.clauses)
    @test check_certificate(ring, cert).status == :proved
    @test occursin("clauses)", repr(cert))

    # The latch that starts at 1 must appear with its real value, not ABC's
    # inverted one: every reachable state satisfies every clause.
    for token in 1:5
        state = Dict("q$i" => i == token for i in 1:5)
        @test all(clause -> any(((n, v),) -> state[n] == v, clause), cert.clauses)
    end
end

@testset "invalid certificates are rejected" begin
    ring = token_ring(4)
    good = pdr(ring).certificate
    @test check_certificate(ring, Certificate([])).status == :falsified  # too weak
    wrong = Certificate([good.clauses; [["q1" => true]]])                # not invariant
    result = check_certificate(ring, wrong)
    @test result.status == :falsified
    @test first.(result.counterexample) == ["go"; ["q$i" for i in 1:4]]
    # A certificate does not carry over to a design that violates the property.
    broken = token_ring(4; inits=[true, true, false, false])
    @test pdr(broken).status == :falsified
    @test pdr(broken).certificate === nothing
    @test check_certificate(broken, good).status == :falsified
    @test_throws ArgumentError check_certificate(ring, Certificate([["nope" => true]]))
    @test_throws ArgumentError check_certificate(ring, good; conflicts=0)
end

@testset "undefined initial values" begin
    # `b` copies `a`, so they agree from the second cycle on, whatever the start.
    c = Circuit()
    x = input!(c, "x")
    a, b = latch!(c, "a"; init=missing), latch!(c, "b"; init=missing)
    started = latch!(c, "started")
    next!(started, true)
    next!(a, a ⊻ x)
    next!(b, a ⊻ x)
    output!(c, "differ", started & (a ⊻ b))
    ntk = Network(c)
    result = pdr(ntk)
    @test isproved(result)
    @test !isempty(result.certificate.clauses)
    @test isproved(check_certificate(ntk, result.certificate))
end

@testset "without latches" begin
    c = Circuit()
    a = input!(c, "violation")  # the name that the obligation prefers
    b = input!(c, "b")
    output!(c, "never", (a & b) & (a ⊻ b))
    for _ in 1:20  # ABC crashes now and then if asked for an invariant here
        result = pdr(Network(c))
        @test isproved(result) && isempty(result.certificate.clauses)
        @test isproved(check_certificate(Network(c), result.certificate))
    end
end

@testset "the obligation is an ordinary network" begin
    ring = token_ring(4)
    ntk = obligation(ring, pdr(ring).certificate)
    @test stats(ntk).latches == 0 && length(output_names(ntk)) == 1
    path = joinpath(DIR, "obligation.aig")
    write_network(path, ntk)
    @test all(s -> !only(simulate(read_network(path), bits(s, 5))), 0:31)
end
