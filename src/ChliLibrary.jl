# Copyright (c) 2020-2021, Bank of Canada
# All rights reserved.

# __precompile__(false)

# CHLI library: load and bindings

using Libdl

###  check_status

export check_status

# deps/FAMEMessages.jl is written by deps/build.jl from the FAME help files. Without
# it (FAME not built yet), use the status codes that FAME.jl itself needs. Tracking
# the folder makes Julia precompile FAME again once the file exists (a missing file
# cannot be tracked on Julia 1.12 and later).
const _messages_file = joinpath(@__DIR__, "..", "deps", "FAMEMessages.jl")
include_dependency(dirname(_messages_file))
if isfile(_messages_file)
    include(_messages_file)
else
    @warn "FAME is not built (deps/FAMEMessages.jl is missing): the CHLI error messages are not available. Run `import Pkg; Pkg.build(\"FAME\")`."
    chli_help_file = "not found"
    chli_status_description = Dict{Int32,String}(
        0 => "Success.",
        13 => "The given object does not exist.",
        18 => "String truncated.",
        67 => "Bad option.",
    )
    const HSUCC = Int32(0)
    const HNOOBJ = Int32(13)
    const HTRUNC = Int32(18)
    const HBOPT = Int32(67)
end

"""
    struct HLIError <: Exception … end

Exception type for errors returned by CHLI calls.
"""
struct HLIError <: Exception
    status::Int32
    msg::String
end
HLIError(st::Int32) = HLIError(st,
    st == 513 ? cfmferr() : get(chli_status_description, st, "Unknown CHLI error."))
Base.showerror(io::IO, e::HLIError) = print(io, "HLI status($(e.status)): $(e.msg)")


"""
    check_status(status)

Check the status code returned by cfmXYZ functions. If status indicates success
we do nothing, otherwise we trigger an HLIError with the error code and the
message.
"""
check_status(status::Ref{Int32}) = check_status(status[])
@inline function check_status(code::Int32)
    code == HSUCC && return
    throw(HLIError(code))
end

function Chli()
    if !haskey(Base.ENV, "FAME")
        @error "FAME environment variable is not set! Will not be able to use FAME."
        return Chli{AbstractFameDatabase}(nothing)
    end
    @static if Sys.iswindows()
        # we need only the basename of the .dll; Windows automatically 
        # decorates it with extension and finds it on the PATH
        chli_lib_path = "chli"
        # ensure  chli.dll file is on the PATH so Windows can find it
        chli_dir = Base.ENV["FAME"] * (Sys.ARCH == :x86_64 ? "\\64" : "")
        if chli_dir ∉ split(Base.ENV["PATH"], ';')
            Base.ENV["PATH"] *= ";" * chli_dir
        end
    elseif Sys.islinux()
        # in Linux libchli.so is located in a subdirectory hli
        # we need to specify the full path to the .so file 
        @static if Sys.ARCH == :x86_64
            chli_lib_path = joinpath(Base.ENV["FAME"], "hli", "64", "libchli.so")
        else
            chli_lib_path = joinpath(Base.ENV["FAME"], "hli", "libchli.so")
        end
    else
        @error "Your OS is not supported. Will not be able to use FAME."
        return Chli{AbstractFameDatabase}(nothing)
    end
    try
        return Chli{FameDatabase}(Libdl.dlopen(chli_lib_path), FameDatabase[], Ref(FameDatabase(-1)))
    catch
        @error "Failed to load CHLI library! Will not be able to use FAME."
        return Chli{AbstractFameDatabase}(nothing)
    end
end


"""
    @cfm_global(:cfmXYZ, type)

Fetch the value of a constant by the given name from the CHLI library.

See also: [`@cfm_call_check`](@ref)
"""
macro cfm_global(symbol, type)
    sym = :($(@__MODULE__).getsym($(QuoteNode(symbol))))
    call_expr = Expr(:call, :cglobal, sym, type)
    return esc(:(unsafe_load($call_expr)))
end

"""
    @fame_call(:fame_XYZ, argTypes, args...)

Build an appropriate ccall to the given fame_XYZ function. 

See also: [`@cfm_call_check`](@ref)
"""
macro fame_call(symbol, argTypes, args...)
    sym = :($(@__MODULE__).getsym($(QuoteNode(symbol))))
    call_expr = Expr(:call, :ccall, sym, :Cint, argTypes, args...)
    return esc(:($call_expr))
end


"""
    @fame_call_check(:fame_XYZ, argTypes, args...)

Build an appropriate ccall to the given fame_XYZ function. This macro also
checks the status and throws an error if not success.

See also: [`@cfm_call_check`](@ref)
"""
macro fame_call_check(symbol, argTypes, args...)
    sym = :($(@__MODULE__).getsym($(QuoteNode(symbol))))
    call_expr = Expr(:call, :ccall, sym, :Cint, argTypes, args...)
    return esc(:(check_status($call_expr)))
end

"""
    @cfm_call(:cfmXYZ, argTypes, args...)

Build an appropriate ccall to the given cfmXYZ function. When using this macro,
include the status variable and check it yourself.

See also: [`@cfm_call_check`](@ref)
"""
macro cfm_call(symbol, argTypes, args...)
    sym = :($(@__MODULE__).getsym($(QuoteNode(symbol))))
    call_expr = Expr(:call, :ccall, sym, :Cvoid, argTypes, args...)
    return esc(:($call_expr))
end

"""
    @cfm_call_check(:cfmXYZ, argTypes, args...)

Call the cfm function and check status. When using this macro, do not include
the status variable.

See also: [`@cfm_call`](@ref)
"""
macro cfm_call_check(symbol)
    sym = :($(@__MODULE__).getsym($(QuoteNode(symbol))))
    return quote
        local st = Ref{Cint}(-1)
        ccall($sym, Cvoid, (Ref{Cint},), st)
        check_status(st)
    end |> esc
end
macro cfm_call_check(symbol, argTypes, args...)
    sym = :($(@__MODULE__).getsym($(QuoteNode(symbol))))
    pushfirst!(argTypes.args, Ref{Cint})
    call_expr = Expr(:call, :ccall, sym, :Cvoid, argTypes, :st, args...)
    return quote
        local st = Ref{Cint}(-1)
        $call_expr
        check_status(st)
    end |> esc
end

# the text of the last FAME error
function cfmferr()
    # cfmferr cuts the text to the length of the string it is given (here 4095
    # bytes). cfmlerr, which gives the length, can return 0 for the first error of a
    # session, so it is not used.
    buf = fill(UInt8(' '), 4096)
    buf[end] = 0x00
    @cfm_call_check(cfmferr, (Ptr{UInt8},), buf)
    return String(rstrip(_c_string(buf)))
end

# A copy of `s` that C may change: cfmnwob, cfmdlob, cfmnlen, cfmgtnl, cfmwtnl and
# cfmopdb trim and uppercase the names they are given, in place. Passing a `String`
# as `Cstring` would let C change the caller's string.
function _c_buffer(s::AbstractString)
    '\0' in s && throw(ArgumentError("embedded NULs are not allowed in C strings: $(repr(s))"))
    return [codeunits(String(s)); 0x00]
end

# the string a C function has written in `buf`, up to the terminating '\0'
_c_string(buf::Vector{UInt8}) = String(buf[1:something(findfirst(iszero, buf), length(buf) + 1)-1])
