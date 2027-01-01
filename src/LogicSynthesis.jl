"""
    LogicSynthesis

High-level Julia interface to [Berkeley ABC](https://github.com/berkeley-abc/abc),
a system for logic synthesis and formal verification.

Circuits are [`Network`](@ref) values. Every operation returns a new network and
leaves its input unchanged, so operations can be chained with `|>`.
"""
module LogicSynthesis

import ABC_jll
using Random: Xoshiro

export Network, NetworkStats, VerificationResult, ABCError
export read_network, write_network, load_library
export strash, balance, rewrite, refactor, resub, fraig, map_lut, map_cells
export orchestrate, deepsyn, explore, Candidate
export stats, input_names, output_names, simulate, cec, isproved
export scleanup, scorr, retime, zero_init, initial_state
export ModelCheckResult, Trace, bmc, pdr, dsec, replay
export Certificate, check_certificate, obligation
export Circuit, Signal, input!, latch!, next!, output!, mux
export inputs, outputs, latches, gates, nodeid, isinverted
export run_command, current_network

include("libabc.jl")
include("session.jl")
include("network.jl")
include("io.jl")
include("synthesis.jl")
include("verification.jl")
include("sequential.jl")
include("circuit.jl")
include("certificate.jl")
include("explore.jl")

end
