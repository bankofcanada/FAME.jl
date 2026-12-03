# Copyright (c) 2020-2026, Bank of Canada
# All rights reserved.

# A stand-in for the CHLI library: each C function that FAME.jl calls is a Julia
# function, and objects are kept in a `Dict`. It allows testing the Julia side of
# FAME.jl where FAME is not installed. It does not reproduce FAME itself.

module MockCHLI

using FAME

const PPY = Dict{Int,Int}(129 => 12, 8 => 365, 9 => 260, 232 => 1, (160:162 .=> 4)...,
    (192:203 .=> 1)..., (204:209 .=> 2)..., (16:22 .=> 52)...)
mutable struct Obj
    cl::Int32
    ty::Int32
    fr::Int32
    fi::Int64
    li::Int64
    data::Any
end
const DB = Dict{String,Obj}()
const ITER = Ref(String[])
const ERRTEXT = Ref("mock error")
const COMMANDS = String[]
wr(p, x) = unsafe_store!(p, x)
str(p) = uppercase(unsafe_string(p))
# cfmnwob, cfmdlob, cfmnlen, cfmgtnl, cfmwtnl and cfmopdb trim and uppercase the
# name they are given, in place
function str_inout(p)
    s = uppercase(strip(unsafe_string(p)))
    c = codeunits(s)
    for j in eachindex(c)
        unsafe_store!(p, c[j], j)
    end
    unsafe_store!(p, 0x00, length(c) + 1)
    return s
end
const NC64 = Ref(1.5e300)
const NA64 = Ref(1.6e300)
const ND64 = Ref(1.7e300)
const NC32 = Ref(1.5f37)
const NA32 = Ref(1.6f37)
const ND32 = Ref(1.7f37)
const NCB = Ref(Cint(1000))
const NAB = Ref(Cint(1001))
const NDB = Ref(Cint(1002))
const NCI = Ref(Int64(-99))
const NAI = Ref(Int64(-98))
const NDI = Ref(Int64(-97))
const CSTR = Ref(Ptr{UInt8}(0))
ok(st) = (wr(st, Cint(0)); nothing)
f_ini(st) = ok(st)
f_fin(st) = ok(st)
f_ver(st, v) = (wr(v, 11.5f0); ok(st))
function f_ferr(st, p)
    # fills the string it is given, up to its terminating '\0'
    m = codeunits(ERRTEXT[])
    n = ccall(:strlen, Csize_t, (Ptr{UInt8},), p)
    for i in 1:n
        unsafe_store!(p, i <= length(m) ? m[i] : UInt8(' '), i)
    end
    ok(st)
end
f_sopt(st, a, b) = ok(st)
f_fame(st, s) = (c = unsafe_string(s); push!(COMMANDS, c); wr(st, startswith(c, "bad") ? Cint(513) : Cint(0)); nothing)
f_opdb(st, k, n, m) = (str_inout(n); wr(k, Cint(1)); ok(st))
f_cldb(st, k) = ok(st)
f_opwk(st, k) = (wr(k, Cint(2)); ok(st))
f_dlob(st, k, n) = haskey(DB, str_inout(n)) ? (delete!(DB, str_inout(n)); ok(st)) : (wr(st, Cint(13)); nothing)
f_nwob(st, k, n, cl, fr, ty, b, o) = (DB[str_inout(n)] = Obj(cl, ty, fr, NCI[], NCI[], nothing); ok(st))
f_iw(k, wk, wc, w, p) = (ITER[] = sort!(collect(keys(DB))); wr(wk, Cint(1)); Cint(0))
function f_nw(wk, name, cl, ty, fr, fi, li, len, p)
    isempty(ITER[]) && return Cint(13)
    c = codeunits(popfirst!(ITER[]))
    for i in 1:len
        unsafe_store!(name, i <= length(c) ? c[i] : 0x00, i)
    end
    unsafe_store!(name, 0x00, len + 1)   # terminator (the buffer has len + 1 bytes)
    return length(c) > len ? Cint(18) : Cint(0)
end
f_fw(wk) = Cint(0)
function f_qi(k, n, cl, ty, fr, fi, li)
    haskey(DB, str(n)) || return Cint(13)
    o = DB[str(n)]
    wr(cl, o.cl); wr(ty, o.ty); wr(fr, o.fr); wr(fi, o.fi); wr(li, o.li)
    return Cint(0)
end
f_ypi(fr, i, y, p) = (wr(i, Int64(y) * PPY[fr] + p - 1); Cint(0))
f_iyp(fr, i, y, p) = (wr(y, Int32(fld(i, PPY[fr]))); wr(p, Int32(mod(i, PPY[fr]) + 1)); Cint(0))
function setr(o, r)
    if r != C_NULL
        x = unsafe_load(r)
        o.fi = x.r_start
        o.li = x.r_end
        return Int(o.li - o.fi + 1)
    end
    o.fi = 0
    o.li = 0
    return 1
end
function wrv(n, r, v)
    o = DB[str(n)]
    k = setr(o, r)
    o.data = [unsafe_load(v, i) for i in 1:k]
    return Cint(0)
end
function rdv(n, v)
    d = DB[str(n)].data
    for i in eachindex(d)
        unsafe_store!(v, d[i], i)
    end
    return Cint(0)
end
f_w(k, n, r, v) = wrv(n, r, v)
f_r(k, n, r, v) = rdv(n, v)
f_wd(k, n, r, ty, v) = wrv(n, r, v)
function f_ws(k, n, r, v)
    o = DB[str(n)]
    m = setr(o, r)
    o.data = [unsafe_string(unsafe_load(v, i)) for i in 1:m]
    return Cint(0)
end
function f_ls(k, n, r, l)
    d = DB[str(n)].data
    for i in eachindex(d)
        unsafe_store!(l, Cint(ncodeunits(d[i])), i)
    end
    return Cint(0)
end
function f_rs(k, n, r, v, l, m)
    d = DB[str(n)].data
    for i in eachindex(d)
        p = unsafe_load(v, i)
        c = codeunits(d[i])
        for j in eachindex(c)
            unsafe_store!(p, c[j], j)
        end
        unsafe_store!(p, 0x00, length(c) + 1)
    end
    return Cint(0)
end
f_nl(st, k, n, a, l) = (wr(l, Cint(ncodeunits(DB[str_inout(n)].data[1]))); ok(st))
function f_gn(st, k, n, a, p, il, ol)
    c = codeunits(DB[str_inout(n)].data[1])
    for j in eachindex(c)
        unsafe_store!(p, c[j], j)
    end
    unsafe_store!(p, 0x00, length(c) + 1)
    ol == C_NULL || wr(ol, Cint(length(c)))
    ok(st)
end
function f_wn(st, k, n, a, p)
    o = DB[str_inout(n)]
    o.fi = 0
    o.li = 0
    o.data = [unsafe_string(p)]
    ok(st)
end
# 0 normal value, 1 NC, 2 NA, 3 ND
mtype(x, codes...) = Cint(something(findfirst(==(x), codes), 0))
f_ispm(st, x, m) = (wr(m, mtype(x, NC64[], NA64[], ND64[])); ok(st))
f_isnm(st, x, m) = (wr(m, mtype(x, NC32[], NA32[], ND32[])); ok(st))
f_isbm(st, x, m) = (wr(m, mtype(x, NCB[], NAB[], NDB[])); ok(st))
f_dm(x, m) = (wr(m, mtype(x, NCI[], NAI[], NDI[])); Cint(0))

const PI = Ptr{Cint}
const S8 = Ptr{UInt8}
const PR = Ptr{FAME.FameRange}
const MOCK = Dict{Symbol,Ptr{Cvoid}}(
    :cfmini => @cfunction(f_ini, Cvoid, (PI,)),
    :cfmfin => @cfunction(f_fin, Cvoid, (PI,)),
    :cfmver => @cfunction(f_ver, Cvoid, (PI, Ptr{Cfloat})),
    :cfmferr => @cfunction(f_ferr, Cvoid, (PI, S8)),
    :cfmsopt => @cfunction(f_sopt, Cvoid, (PI, S8, S8)),
    :cfmfame => @cfunction(f_fame, Cvoid, (PI, S8)),
    :cfmopdb => @cfunction(f_opdb, Cvoid, (PI, PI, S8, Cint)),
    :cfmcldb => @cfunction(f_cldb, Cvoid, (PI, Cint)),
    :cfmopwk => @cfunction(f_opwk, Cvoid, (PI, PI)),
    :cfmdlob => @cfunction(f_dlob, Cvoid, (PI, Cint, S8)),
    :cfmnwob => @cfunction(f_nwob, Cvoid, (PI, Cint, S8, Cint, Cint, Cint, Cint, Cint)),
    :fame_init_wildcard => @cfunction(f_iw, Cint, (Cint, PI, S8, Cint, S8)),
    :fame_get_next_wildcard => @cfunction(f_nw, Cint, (Cint, S8, PI, PI, PI, Ptr{Int64}, Ptr{Int64}, Cint, PI)),
    :fame_free_wildcard => @cfunction(f_fw, Cint, (Cint,)),
    :fame_quick_info => @cfunction(f_qi, Cint, (Cint, S8, PI, PI, PI, Ptr{Int64}, Ptr{Int64})),
    :fame_year_period_to_index => @cfunction(f_ypi, Cint, (Cint, Ptr{Int64}, Cint, Cint)),
    :fame_index_to_year_period => @cfunction(f_iyp, Cint, (Cint, Int64, PI, PI)),
    :fame_write_precisions => @cfunction(f_w, Cint, (Cint, S8, PR, Ptr{Float64})),
    :fame_get_precisions => @cfunction(f_r, Cint, (Cint, S8, PR, Ptr{Float64})),
    :fame_write_numerics => @cfunction(f_w, Cint, (Cint, S8, PR, Ptr{Float32})),
    :fame_get_numerics => @cfunction(f_r, Cint, (Cint, S8, PR, Ptr{Float32})),
    :fame_write_booleans => @cfunction(f_w, Cint, (Cint, S8, PR, PI)),
    :fame_get_booleans => @cfunction(f_r, Cint, (Cint, S8, PR, PI)),
    :fame_write_dates => @cfunction(f_wd, Cint, (Cint, S8, PR, Cint, Ptr{Int64})),
    :fame_get_dates => @cfunction(f_r, Cint, (Cint, S8, PR, Ptr{Int64})),
    :fame_write_strings => @cfunction(f_ws, Cint, (Cint, S8, PR, Ptr{S8})),
    :fame_len_strings => @cfunction(f_ls, Cint, (Cint, S8, PR, PI)),
    :fame_get_strings => @cfunction(f_rs, Cint, (Cint, S8, PR, Ptr{S8}, PI, PI)),
    :cfmnlen => @cfunction(f_nl, Cvoid, (PI, Cint, S8, Cint, PI)),
    :cfmgtnl => @cfunction(f_gn, Cvoid, (PI, Cint, S8, Cint, S8, Cint, PI)),
    :cfmwtnl => @cfunction(f_wn, Cvoid, (PI, Cint, S8, Cint, S8)),
    :cfmispm => @cfunction(f_ispm, Cvoid, (PI, Cdouble, PI)),
    :cfmisnm => @cfunction(f_isnm, Cvoid, (PI, Cfloat, PI)),
    :cfmisbm => @cfunction(f_isbm, Cvoid, (PI, Cint, PI)),
    :fame_date_missing_type => @cfunction(f_dm, Cint, (Int64, PI)),
)
for (s, r) in (:FPRCNC => NC64, :FPRCNA => NA64, :FPRCND => ND64,
    :FNUMNC => NC32, :FNUMNA => NA32, :FNUMND => ND32,
    :FBOONC => NCB, :FBOONA => NAB, :FBOOND => NDB,
    :FAME_INDEX_NC => NCI, :FAME_INDEX_NA => NAI, :FAME_INDEX_ND => NDI,
    :FSTRNC => CSTR, :FSTRNA => CSTR, :FSTRND => CSTR)
    MOCK[s] = Ptr{Cvoid}(Base.unsafe_convert(Ptr{eltype(r)}, r))
end
Core.eval(FAME, :(getsym(sym::Symbol) = $MOCK[sym]))
Core.eval(FAME, :(Chli() = Chli{FameDatabase}(Ptr{Nothing}(1), FameDatabase[], Ref(FameDatabase(-1)))))
Core.eval(FAME, :(close_chli() = nothing))   # nothing to unload

const MISSING = (; NC64, NA64, ND64, NC32, NA32, ND32, NCB, NAB, NDB, NCI, NAI, NDI)

function reset()
    FAME.chli.workdb[] = FAME.FameDatabase(-1)
    empty!(FAME.chli.opendb)
    empty!(DB)
    empty!(COMMANDS)
    ERRTEXT[] = "mock error"
    return
end

end # module
