# ABC keeps its state in process-wide globals, so there is one session, started
# on first use, and every call into the library holds SESSION_LOCK.

const SESSION_LOCK = ReentrantLock()
const FRAME = Ref{Ptr0}(C_NULL)

# Incremented whenever the cell library may have been replaced. Mapped networks
# point into the library they were mapped with, which ABC frees on replacement.
const LIBRARY_GENERATION = Ref(1)

# Finalizers can run at any point, including while ABC is busy, so they only
# queue the pointer. `with_abc` frees the queue.
const PENDING_LOCK = Threads.SpinLock()
const PENDING = Ptr0[]

"""
    ABCError

Thrown when ABC reports a failure, or returns success without producing the
expected result. `output` holds whatever ABC printed.
"""
struct ABCError <: Exception
    message::String
    output::String
end

function Base.showerror(io::IO, e::ABCError)
    print(io, "ABCError: ", e.message)
    isempty(e.output) || print(io, "\nABC output:\n", e.output)
end

function with_abc(f)
    lock(SESSION_LOCK) do
        FRAME[] == C_NULL && start_session()
        free_pending()
        f(FRAME[])
    end
end

function start_session()
    ABC_jll.is_available() ||
        error("ABC_jll has no ABC library for this platform ($(Sys.MACHINE))")
    @ccall libabc.Abc_Start()::Cvoid
    FRAME[] = @ccall libabc.Abc_FrameGetGlobalFrame()::Ptr0
    # Otherwise ABC appends every command to `abc.history` in the current directory.
    @ccall libabc.Abc_FrameSetBatchMode(1::Cint)::Cvoid
    # Defines the usual aliases, such as `resyn2`.
    status, output = execute(FRAME[], "source $(quote_path(ABC_jll.abc_rc))")
    status == 0 || @warn "Could not load ABC's standard aliases" output
    return nothing
end

function free_pending()
    pointers = lock(PENDING_LOCK) do
        isempty(PENDING) ? Ptr0[] : splice!(PENDING, 1:length(PENDING))
    end
    foreach(ntk_delete, pointers)
end

# Run a command line and return its status and everything it printed.
function execute(frame::Ptr0, command::AbstractString)
    mktemp() do _, io
        Base.Libc.flush_cstdio()
        status = redirect_stdio(stdout=io, stderr=io) do
            try
                @ccall libabc.Cmd_CommandExecute(frame::Ptr0, command::Cstring)::Cint
            finally
                Base.Libc.flush_cstdio()
            end
        end
        seekstart(io)
        return Int(status), clean_output(read(io, String))
    end
end

# Drop terminal colours and surrounding whitespace.
clean_output(text) = String(strip(replace(text, r"\e\[[0-9;]*m" => "")))

# As `execute`, but throws on failure. ABC often returns 0 after printing an
# error, so its "Error:" prefix counts as failure too.
function execute_checked(frame::Ptr0, command::AbstractString)
    before = library_pointers()
    status, output = execute(frame, command)
    if library_pointers() != before || occursin(r"lib|scl|super|\bso(urce)?\b", command)
        LIBRARY_GENERATION[] += 1
    end
    if status != 0 || occursin(r"^Error:"m, output)
        throw(ABCError("command failed: $command", output))
    end
    return output
end

# ABC has no escape character, cannot represent these characters, and asserts
# (killing the process) on paths of 900 bytes or more.
is_plain_path(path) =
    ncodeunits(path) < 900 && !any(c -> c in "'\"\\>" || iscntrl(c), path)

function quote_path(path::AbstractString)
    is_plain_path(path) || throw(ArgumentError("ABC cannot handle this path: $(repr(path))"))
    return "\"$path\""
end

# Call `f` with a path to the same file contents that ABC can parse.
function with_plain_path(f, path::AbstractString; spaces::Bool=true)
    is_plain_path(path) && (spaces || !(' ' in path)) && return f(path)
    mktempdir() do dir
        f(cp(path, joinpath(dir, "input" * splitext(path)[2])))
    end
end

"""
    run_command(command) -> String

Run a raw ABC command line, such as `"read_blif a.blif; print_stats"`, and
return what it printed. Throws [`ABCError`](@ref) if ABC reports a failure.

This works on the session's own current network, which every other function in
this package discards. Use [`current_network`](@ref) to keep it, or
[`run_command(ntk, command)`](@ref run_command(::Network, ::AbstractString)).

Some invalid input makes ABC abort, which ends the Julia process.
"""
run_command(command::AbstractString) =
    with_abc(frame -> execute_checked(frame, command))
