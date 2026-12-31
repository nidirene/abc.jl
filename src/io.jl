const NETWORK_FORMATS = (".aig", ".blif", ".v", ".bench", ".eqn", ".pla")

function require_format(path, formats)
    ext = splitext(path)[2]
    ext in formats || throw(ArgumentError(
        "unsupported file extension $(repr(ext)); expected one of $(join(formats, ", "))"))
    return ext
end

require_file(path) =
    isfile(path) || throw(ArgumentError("no such file: $(repr(path))"))

# ABC aborts on some malformed files, which would end the Julia process. Try the
# command in a separate ABC process first and turn a crash into an exception.
function trial_run(command)
    out = IOBuffer()
    process = mktempdir() do dir  # ABC creates a history file where it runs
        abc = Cmd(`$(ABC_jll.abc()) -c $command`; dir, ignorestatus=true)
        run(pipeline(abc; stdin=devnull, stdout=out, stderr=out))
    end
    if process.termsignal != 0 || process.exitcode != 0
        throw(ABCError("ABC crashed in a trial run of: $command",
                       clean_output(String(take!(out)))))
    end
end

function warn_about(output, path)
    occursin("Warning:", output) && @warn "ABC warned while reading $path" output
end

"""
    read_network(path; check=true) -> Network

Read a circuit. The extension selects the format: `.aig` (binary AIGER),
`.blif`, `.v` (structural Verilog), `.bench`, `.eqn` or `.pla`.

ABC aborts on some malformed files. With `check`, the file is first read in a
separate process, so that such a file throws instead of ending Julia. Set it to
`false` to save that time on files known to be valid.
"""
function read_network(path::AbstractString; check::Bool=true)
    ext = require_format(path, NETWORK_FORMATS)
    require_file(path)
    if ext == ".aig" && open(io -> read(io, 4), path) != b"aig "
        throw(ArgumentError("not a binary AIGER file: $(repr(path))"))
    end
    with_plain_path(abspath(path)) do plain
        command = "read $(quote_path(plain))"
        check && trial_run(command)
        with_abc() do frame
            frame_clear(frame)
            output = execute_checked(frame, command)
            ntk = take_current(frame, command, output)
            # ABC would use the whole path, which then appears in written files.
            ext == ".aig" && ntk_rename(ntk.ptr, splitext(basename(path))[1])
            warn_about(output, path)
            return ntk
        end
    end
end

"""
    write_network(path, ntk) -> path

Write a circuit in the format given by the extension; see [`read_network`](@ref).
`.aig` and `.bench` hold only AIGs, so other networks are converted. `.pla`
needs a network with at most one level of logic. `.v` gains an input named
`clock` if the network has latches. An existing file is replaced
only after ABC has written the network successfully.
"""
function write_network(path::AbstractString, ntk::Network)
    ext = require_format(path, NETWORK_FORMATS)
    mktempdir() do dir
        file = joinpath(dir, "output" * ext)
        with_network(ntk) do frame, ptr
            frame_clear(frame)
            frame_replace(frame, ntk_dup(ptr))
            if ext in (".aig", ".bench") && !is_aig(header(ptr))
                require_no_black_boxes(ptr)
                execute_checked(frame, "strash")
            end
            output = execute_checked(frame, "write $(quote_path(file))")
            frame_clear(frame)
            isfile(file) && filesize(file) > 0 ||
                throw(ABCError("could not write the network as $ext", output))
        end
        write(path, read(file))
    end
    return path
end

# Smallest circuit that exercises the mapper.
const TRIAL_BLIF = """
.model trial
.inputs a b
.outputs y
.names a b y
11 1
.end
"""

"""
    load_library(path; check=true)

Load the standard-cell library used by [`map_cells`](@ref), from a Liberty
(`.lib`) or `.genlib` file. The session holds one library. Loading another
invalidates networks mapped with the previous one: using them throws an error.

With `check`, the library is first loaded and used in a separate process, because
ABC aborts on some malformed or unusual libraries; see [`read_network`](@ref).
"""
function load_library(path::AbstractString; check::Bool=true)
    ext = require_format(path, (".lib", ".genlib"))
    require_file(path)
    # The mapper cuts the library's name at the first space.
    with_plain_path(abspath(path); spaces=false) do plain
        reader = ext == ".lib" ? "read_lib" : "read_genlib"
        command = "$reader $(quote_path(plain))"
        if check
            mktempdir() do dir
                circuit = joinpath(dir, "trial.blif")
                write(circuit, TRIAL_BLIF)
                trial_run("$command; read_blif $(quote_path(circuit)); map")
            end
        end
        with_abc() do frame
            frame_clear(frame)
            # ABC would keep preferring the Liberty data over a new genlib.
            ext == ".genlib" && frame_unload_liberty(frame)
            output = execute_checked(frame, command)
            if first(library_pointers()) == C_NULL || occursin("cannot be used", output)
                throw(ABCError("could not load the cell library $(repr(path))", output))
            end
        end
    end
    return nothing
end
