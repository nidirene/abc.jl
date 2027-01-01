# Reference

```@docs
LogicSynthesis
```

## Networks and files

```@docs
Network
read_network
write_network
stats
NetworkStats
input_names
output_names
simulate
```

## Circuits

```@docs
Circuit
Signal
input!
latch!
next!
output!
mux
inputs
outputs
latches
gates
nodeid
isinverted
Network(::Circuit)
```

## Optimization

```@docs
strash
balance
rewrite
refactor
resub
orchestrate
deepsyn
fraig
explore
Candidate
```

## Mapping

```@docs
map_lut
load_library
map_cells
```

## Sequential synthesis

```@docs
initial_state
zero_init
scleanup
scorr
retime
```

## Verification

```@docs
cec
VerificationResult
isproved
dsec
bmc
pdr
ModelCheckResult
Trace
replay
Certificate
check_certificate
obligation
```

## ABC

```@docs
run_command
current_network
ABCError
```
