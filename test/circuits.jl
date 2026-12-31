# Generators for small test circuits.

# n-bit ripple-carry adder in BLIF. `bug` makes the top sum bit ignore its carry.
# `reversed` declares the inputs in the opposite order.
function adder_blif(n; bug=false, reversed=false)
    inputs = [["a$i" for i in 0:n-1]; ["b$i" for i in 0:n-1]]
    reversed && reverse!(inputs)
    io = IOBuffer()
    println(io, ".model adder\n.inputs ", join(inputs, " "))
    println(io, ".outputs ", join(["s$i" for i in 0:n-1], " "), " cout")
    println(io, ".names c0")
    for i in 0:n-1
        if bug && i == n - 1
            println(io, ".names a$i b$i s$i\n10 1\n01 1")
        else
            println(io, ".names a$i b$i c$i s$i\n100 1\n010 1\n001 1\n111 1")
        end
        println(io, ".names a$i b$i c$i c$(i+1)\n11- 1\n1-1 1\n-11 1")
    end
    println(io, ".names c$n cout\n1 1\n.end")
    return String(take!(io))
end

# 2-bit counter with enable.
const COUNTER_BLIF = """
.model counter
.inputs en
.outputs o0 o1
.latch n0 q0 0
.latch n1 q1 0
.names en q0 n0
10 1
01 1
.names en q0 q1 n1
110 1
0-1 1
-01 1
.names q0 o0
1 1
.names q1 o1
1 1
.end
"""

const GENLIB = """
GATE inv   1.0 O=!a;       PIN * INV 1 999 1.0 0.0 1.0 0.0
GATE nand2 2.0 O=!(a*b);   PIN * INV 1 999 1.0 0.0 1.0 0.0
GATE nor2  2.0 O=!(a+b);   PIN * INV 1 999 1.0 0.0 1.0 0.0
GATE zero  0.0 O=CONST0;
GATE one   0.0 O=CONST1;
"""

# Small Liberty library whose delay tables have `points` slews and loads. ABC
# needs three: with two it derives a NaN delay and the mapper aborts.
function liberty(points=3)
    row(v) = "\"" * join(first(v, points), ", ") * "\""
    slews, loads = row([0.01, 0.05, 0.1]), row([0.001, 0.005, 0.01])
    rows = first([[0.05, 0.07, 0.10], [0.055, 0.08, 0.11], [0.06, 0.09, 0.12]], points)
    table(name) = "$name (t) { index_1($slews); index_2($loads); values($(join(row.(rows), ", "))); }"
    pin(p) = "pin ($p) { direction : input; capacitance : 0.001; }"
    arc(p) = "timing () { related_pin : \"$p\"; timing_sense : negative_unate; " *
             join(table.(["cell_rise", "cell_fall", "rise_transition", "fall_transition"]), " ") * " }"
    cell(name, area, f, pins) = "cell ($name) { area : $area; $(join(pin.(pins), " ")) " *
        "pin (Y) { direction : output; function : \"$f\"; max_capacitance : 0.1; $(join(arc.(pins), " ")) } }"
    return """
    library (tiny) {
      delay_model : table_lookup;
      time_unit : "1ns";
      capacitive_load_unit (1, pf);
      lu_table_template (t) { variable_1 : input_net_transition; variable_2 : total_output_net_capacitance; index_1($slews); index_2($loads); }
      $(cell("INV", 1.0, "!A", ["A"]))
      $(cell("NAND2", 2.0, "!(A&B)", ["A", "B"]))
      $(cell("NOR2", 2.0, "!(A|B)", ["A", "B"]))
      $(cell("AND2", 3.0, "(A&B)", ["A", "B"]))
    }
    """
end

# n-bit counter with enable, starting at `init` (one BLIF latch value per bit, low
# bit first; 3 is unknown). Output `bad` is 1 when the count equals `target`. With
# `limit`, the counter wraps to 0 after that value.
function counter_blif(n; target, limit=nothing, init="0"^n)
    minterm(v) = join(isodd(v >> i) ? "1" : "0" for i in 0:n-1)
    qs = join(["q$i" for i in 0:n-1], " ")
    io = IOBuffer()
    println(io, ".model cnt\n.inputs en\n.outputs bad")
    foreach(i -> println(io, ".latch d$i q$i $(init[i+1])"), 0:n-1)
    println(io, limit === nothing ? ".names wrap" : ".names $qs wrap\n$(minterm(limit)) 1")
    println(io, ".names en c0\n1 1")
    for i in 0:n-1
        println(io, ".names q$i c$i c$(i+1)\n11 1")
        println(io, ".names q$i c$i en wrap d$i\n100- 1\n1010 1\n0110 1")
    end
    println(io, ".names $qs bad\n$(minterm(target)) 1\n.end")
    return String(take!(io))
end

# n-bit array multiplier with registered operands. Proving that swapping the
# operands makes no difference is hard for SAT solvers.
function multiplier_blif(n; swapped)
    x, y = swapped ? ("b", "a") : ("a", "b")
    io = IOBuffer()
    println(io, ".model mult\n.inputs ", join(["a$i b$i" for i in 0:n-1], " "))
    println(io, ".outputs ", join(["p$i" for i in 0:2n-1], " "))
    foreach(i -> println(io, ".latch a$i ra$i 0\n.latch b$i rb$i 0"), 0:n-1)
    println(io, ".names zero")
    column = fill("zero", 2n)
    for i in 0:n-1
        carry = "zero"
        for j in 0:n-1
            id, old = "$(i)_$j", column[i+j+1]
            println(io, ".names r$x$i r$y$j t$id\n11 1")
            println(io, ".names t$id $old $carry s$id\n100 1\n010 1\n001 1\n111 1")
            println(io, ".names t$id $old $carry c$id\n11- 1\n1-1 1\n-11 1")
            column[i+j+1], carry = "s$id", "c$id"
        end
        column[i+n+1] = carry
    end
    foreach(i -> println(io, ".names $(column[i+1]) p$i\n1 1"), 0:2n-1)
    println(io, ".end")
    return String(take!(io))
end
