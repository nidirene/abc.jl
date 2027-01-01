# Technology mapping

Mapping turns an AIG into the parts that a chip offers: look-up tables (LUTs) for an
FPGA, or standard cells for an ASIC. Optimize before you map.

## Look-up tables

```@setup mapping
using LogicSynthesis
function adder(n)
    c = Circuit("adder")
    a = [input!(c, "a$i") for i in 0:n-1]
    b = [input!(c, "b$i") for i in 0:n-1]
    carry = false
    for i in 1:n
        output!(c, "s$(i-1)", a[i] ⊻ b[i] ⊻ carry)
        carry = (a[i] & b[i]) | (carry & (a[i] ⊻ b[i]))
    end
    output!(c, "cout", carry)
    return Network(c)
end
ntk = adder(16)
```

[`map_lut`](@ref) takes the number of inputs of each table. In the statistics, nodes
are then LUTs:

```@example mapping
map_lut(ntk, 6)
```

It minimizes depth first. Use `area=true` to minimize the number of tables instead.

`effort=:high` tries several ways of mapping and keeps the best. On the `i10`
benchmark it needs 542 tables and 8 levels instead of 612 and 11, in about half a
second:

```@example mapping
map_lut(ntk, 6; effort=:high)
```

## Standard cells

Load a library, in Liberty (`.lib`) or `.genlib` format, and then map. This example
writes a tiny library first:

```@example mapping
library = joinpath(mktempdir(), "tiny.genlib")
write(library, """
GATE inv   1.0 O=!a;     PIN * INV 1 999 0.5 0.1 0.5 0.1
GATE nand2 2.0 O=!(a*b); PIN * INV 1 999 1.0 0.2 1.0 0.2
GATE nor2  2.0 O=!(a+b); PIN * INV 1 999 1.2 0.2 1.2 0.2
GATE zero  0.0 O=CONST0;
GATE one   0.0 O=CONST1;
""")
load_library(library)

mapped = map_cells(ntk)
stats(mapped).area, stats(mapped).delay
```

Area and delay use the units of the library, except that ABC converts Liberty delays
to picoseconds.

!!! warning "One library at a time"
    ABC holds a single cell library. Loading another one makes networks that were
    mapped with the previous one unusable, and using them raises an error. Write
    them to a file first.

To search for the best trade-off between area and delay, combine mapping with
[`explore`](@ref):

```@example mapping
explore(ntk; seconds=2, mapper=map_cells)
```
