# Raw bindings. Nothing here takes the session lock: call these only from
# inside `with_abc`.

const Ptr0 = Ptr{Cvoid}
const libabc = ABC_jll.libabc

# Leading fields of `struct Abc_Ntk_t_` (src/base/abc/abc.h). ABC only exposes
# the counts through inline functions, so they have to be read from memory. The
# layout belongs to the ABC commit that ABC_jll packages: check it before
# widening the ABC_jll compat bound. The tests compare it with `print_stats`.
struct NtkHeader
    type::Cint
    func::Cint
    name::Ptr{Cchar}
    spec::Ptr{Cchar}
    name_manager::Ptr0
    objs::Ptr0
    pis::Ptr0
    pos::Ptr0
    cis::Ptr0
    cos::Ptr0
    pios::Ptr0
    boxes::Ptr0
    ltl_properties::Ptr0
    counts::NTuple{11,Cint}
end

const NTK_STRASH = 3
const FUNC_MAP = 4
const OBJ_NODE = 7
const OBJ_LATCH = 8

struct VecPtr
    capacity::Cint
    size::Cint
    data::Ptr{Ptr0}
end

# Header of `Abc_Cex_t`; the bits follow it as 32-bit words.
struct CexHeader
    output::Cint
    frame::Cint
    nregs::Cint
    npis::Cint
    nbits::Cint
end

header(ntk::Ptr0) = unsafe_load(Ptr{NtkHeader}(ntk))
is_aig(h::NtkHeader) = h.type == NTK_STRASH
is_mapped(h::NtkHeader) = h.func == FUNC_MAP
count_objects(h::NtkHeader, kind) = Int(h.counts[kind+1])
vec_length(v::Ptr0) = Int(unsafe_load(Ptr{VecPtr}(v)).size)

function vec_items(v::Ptr0)
    vec = unsafe_load(Ptr{VecPtr}(v))
    return [unsafe_load(vec.data, i) for i in 1:vec.size]
end

object_name(obj::Ptr0) = unsafe_string(@ccall libabc.Abc_ObjName(obj::Ptr0)::Cstring)
object_names(v::Ptr0) = String[object_name(o) for o in vec_items(v)]

# ABC has no function for this. It owns the string and releases it with `free`.
function ntk_rename(ntk::Ptr0, name::String)
    field = Ptr{Ptr{Cchar}}(ntk + fieldoffset(NtkHeader, 3))
    Libc.free(unsafe_load(field))
    unsafe_store!(field, @ccall strdup(name::Cstring)::Ptr{Cchar})
    return nothing
end

ntk_dup(ntk::Ptr0) = @ccall libabc.Abc_NtkDup(ntk::Ptr0)::Ptr0
ntk_delete(ntk::Ptr0) = @ccall libabc.Abc_NtkDelete(ntk::Ptr0)::Cvoid
ntk_strash(ntk::Ptr0) =
    @ccall libabc.Abc_NtkStrash(ntk::Ptr0, 0::Cint, 1::Cint, 0::Cint)::Ptr0
ntk_short_names(ntk::Ptr0) = @ccall libabc.Abc_NtkShortNames(ntk::Ptr0)::Cvoid
ntk_level(ntk::Ptr0) = Int(@ccall libabc.Abc_NtkLevel(ntk::Ptr0)::Cint)
ntk_area(ntk::Ptr0) = @ccall libabc.Abc_NtkGetMappedArea(ntk::Ptr0)::Cdouble
ntk_delay(ntk::Ptr0) =
    @ccall libabc.Abc_NtkDelayTrace(ntk::Ptr0, C_NULL::Ptr0, C_NULL::Ptr0, 0::Cint)::Cfloat
ntk_miter(a::Ptr0, b::Ptr0, combinational) = @ccall libabc.Abc_NtkMiter(
    a::Ptr0, b::Ptr0, combinational::Cint, 0::Cint, 0::Cint, 0::Cint)::Ptr0
ntk_miter_constant(m::Ptr0) = @ccall libabc.Abc_NtkMiterIsConstant(m::Ptr0)::Cint
ntk_simulate(ntk::Ptr0, model::Vector{Cint}) =
    @ccall libabc.Abc_NtkVerifySimulatePattern(ntk::Ptr0, model::Ptr{Cint})::Ptr{Cint}

# One character per latch: '0', '1', or 'x' if undefined.
function ntk_initial_values(ntk::Ptr0)
    text = @ccall libabc.Abc_NtkCollectLatchValuesStr(ntk::Ptr0)::Ptr{Cchar}
    values = unsafe_string(text)
    Libc.free(text)
    return values
end

frame_network(frame::Ptr0) = @ccall libabc.Abc_FrameReadNtk(frame::Ptr0)::Ptr0
frame_replace(frame::Ptr0, ntk::Ptr0) =
    @ccall libabc.Abc_FrameReplaceCurrentNetwork(frame::Ptr0, ntk::Ptr0)::Cvoid
# Also forgets the last verdict: in batch mode, several provers do nothing while
# one is set.
function frame_clear(frame::Ptr0)
    @ccall libabc.Abc_FrameDeleteAllNetworks(frame::Ptr0)::Cvoid
    @ccall libabc.Abc_FrameClearVerifStatus(frame::Ptr0)::Cvoid
end
frame_unload_liberty(frame::Ptr0) = @ccall libabc.Scl_End(frame::Ptr0)::Cvoid
frame_status(frame::Ptr0) = @ccall libabc.Abc_FrameReadProbStatus(frame::Ptr0)::Cint
frame_cex(frame::Ptr0) = @ccall libabc.Abc_FrameReadCex(frame::Ptr0)::Ptr0
library_pointers() = (
    (@ccall libabc.Abc_FrameReadLibGen()::Ptr0),
    (@ccall libabc.Abc_FrameReadLibScl()::Ptr0),
)
