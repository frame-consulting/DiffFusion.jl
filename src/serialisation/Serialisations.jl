
"""
This file defines methods to serialise and de-serialise data structures.

We serialise an object into an ordered dictionary of the general form

    typename : TypeName
    constructor : function_name
    field_name_1 : field_value_1
    ...
    field_name_n : field_value_n

Dictionary keys are strings, dictionary values are strings, numbers o
ordered dictionaries of component structures.

We utilise multiple dispatch to specify serialisation recursively.
"""

"""
A regular expression to match the type name with type parameters.

We match, e.g.,
 - DiffFusion.ZeroCurve,
 - DiffFusion.ZeroCurve{Float64},
 - Array{Float64, 3}
"""
const _type_pattern = r"\A(DiffFusion\.|)([A-Za-z]+)(\{.+\})?\Z"


"""
    _type_name_long(o::Any)

Return type name as string with "DiffFusion....".
"""
function _type_name_long(o::Any)
    s = string(typeof(o))
    m = match(_type_pattern, s)
    @assert !isnothing(m) && length(m) == 3
    return m[1] * m[2]
end

"""
    _type_name_short(o::Any)

Return type name as string without "DiffFusion....".
"""
function _type_name_short(o::Any)
    s = string(typeof(o))
    m = match(_type_pattern, s)
    @assert !isnothing(m) && length(m) == 3
    return m[2]
end

"""
    serialise_struct(o::Any)

Create a dictionary from an arbitrary struct object
"""
function serialise_struct(o::Any)
    @assert isstructtype(typeof(o))
    d = OrderedDict{String, Any}()
    d["typename"] = _type_name_long(o)
    d["constructor"] = _type_name_short(o)
    for name in propertynames(o)
        d[string(name)] = serialise(getfield(o, name))
    end
    return d
end

"Identifyiers used to specify a reference for serialisation."
const _serialise_key_references = ("{", "}")

"""
    serialise_key(alias::String)

Serialise an alias as a key.

This is required to capture object dependencies for de-serialisation. 
"""
function serialise_key(alias::String)
    return _serialise_key_references[1] * alias * _serialise_key_references[2]
    # return alias
end


"""
    serialise(o::Any)

Serialise an arbitrary object.
"""
function serialise(o::Any)
    if !isstructtype(typeof(o))
        error("Method serialise needs to be implemented for non-struct type.")
    end
    return serialise_struct(o)
end

"""
    serialise(o::Future)

Serialise a Future object from a `remotecall(...)`.

This operation is blocking. We require that the result is calculated such that
it actually can be serialised.
"""
serialise(o::Future) = serialise(fetch(o))

"""
    serialise(o::Nothing)

Serialise Nothing.
"""
serialise(o::Nothing) = string(o)

"""
    serialise(o::AbstractString)

Serialise String.
"""
serialise(o::AbstractString) = string(o)

"""
    serialise(o::Integer)

Serialise Integer.
"""
serialise(o::Integer) = Int(o)

"""
    serialise(o::ModelValue)

Serialise Float.
"""
serialise(o::ModelValue) = Float64(o)

"""
    serialise(o::Function)

Serialise a Function object.

Note, the result is not directly de-serialisable. Set key/value in dictionary.
"""
serialise(o::Function) = serialise_key(string(o))

"""
    serialise(o::AbstractDict)

Serialise dictionaries.
"""
function serialise(o::AbstractDict)
    d = OrderedDict{String, Any}()
    for key in keys(o)
        d[string(key)] = serialise(o[key])
    end
    return d
end



"""
    deserialise(
        o::String,
        d::Union{AbstractDict, Nothing} = nothing;
        validate_keys::Bool = true,
        coerce_numbers::Bool = true,
    )

De-serialise strings.

We incorporate some logic to handle external references.

We allow that the repository disctionary `d` contains remote call
`Futures`. However, we want to ensure that the method returns actual
objects. Thus, we `fetch` any `Future` within this method.

The keyword arguments `validate_keys` and `coerce_numbers` are accepted for
call-site uniformity and passed through to nested de-serialisation calls;
they have no effect on strings themselves. See `deserialise_object`.
"""
function deserialise(
    o::String,
    d::Union{AbstractDict, Nothing} = nothing;
    validate_keys::Bool = true,
    coerce_numbers::Bool = true,
)
    if o == "nothing"
        return nothing
    end
    n_first = length(_serialise_key_references[1])
    n_last = length(_serialise_key_references[2])
    if (length(o) >= n_first + n_last) &&
        (first(o, n_first) == _serialise_key_references[1]) &&
        (last(o, n_last) == _serialise_key_references[2])
        # we found a key
        dict_key = o[begin+n_first:end-n_last]
        @assert !isnothing(d)
        @assert haskey(d, dict_key)
        obj = d[dict_key]
        if isa(obj, Future)
            return fetch(obj)
        end
        return obj
    end
    return o
end

"""
    deserialise(
        o::Number,
        d::Union{AbstractDict, Nothing} = nothing;
        validate_keys::Bool = true,
        coerce_numbers::Bool = true,
    )

De-serialise numbers.

The keyword arguments `validate_keys` and `coerce_numbers` are accepted for
call-site uniformity and passed through to nested de-serialisation calls;
they have no effect on numbers themselves. See `deserialise_object`.
"""
function deserialise(
    o::Number,
    d::Union{AbstractDict, Nothing} = nothing;
    validate_keys::Bool = true,
    coerce_numbers::Bool = true,
)
    return o
end


"""
    deserialise(
        o::AbstractDict,
        d::Union{AbstractDict, Nothing} = nothing;
        validate_keys::Bool = true,
        coerce_numbers::Bool = true,
    )

De-serialise dictionary.

The keyword arguments `validate_keys` and `coerce_numbers` are passed through
to nested de-serialisation calls. See `deserialise_object`.
"""
function deserialise(
    o::AbstractDict,
    d::Union{AbstractDict, Nothing} = nothing;
    validate_keys::Bool = true,
    coerce_numbers::Bool = true,
)
    if haskey(o, "typename")
        return deserialise_object(o, d; validate_keys = validate_keys, coerce_numbers = coerce_numbers)
    end
    return Dict((
        key => deserialise(o[key], d; validate_keys = validate_keys, coerce_numbers = coerce_numbers)
        for key in keys(o)
    ))
end


"""
    _vararg_info(p)

Inspect a method signature parameter `p`. Return `nothing` if `p` is a regular
(fixed-arity) parameter type, or a tuple `(T, n)` if `p` is a `Vararg`
parameter with element type `T`. Here, `n` is the fixed number of repetitions
for `Vararg{T, n}` with known `n`, and `nothing` for unbounded `Vararg{T}`
(including `Vararg{T, N}` with unknown `N`).

Two representations of `Vararg` in method signatures need to be handled:
 - `Core.TypeofVararg` values with fields `T` and `N` (recent Julia versions),
 - `DataType`s with `name.name == :Vararg` (older Julia versions).

`UnionAll` wrappers are unwrapped before inspection. Note that `Vararg{T, n}`
with known `n` typically appears expanded as `n` separate parameters in the
signature tuple; the explicit handling above is a safeguard. In particular,
`UnionAll` parameter types such as `AbstractVector` or `AbstractMatrix` are
NOT varargs and must not be treated as such.
"""
function _vararg_info(p)
    q = p
    while isa(q, UnionAll)
        q = q.body
    end
    if isa(q, Core.TypeofVararg)
        n = isdefined(q, :N) ? q.N : nothing
        return (q.T, n)
    end
    if isa(q, DataType) && q.name.name == :Vararg
        ps = q.parameters
        T = length(ps) >= 1 ? ps[1] : Any
        n = length(ps) >= 2 ? ps[2] : nothing
        return (T, n)
    end
    return nothing
end


"""
    _method_accepts_nargs(m::Method, n_args::Int)

Return `true` if method `m` accepts `n_args` positional arguments.
"""
function _method_accepts_nargs(m::Method, n_args::Int)
    sig = Base.unwrap_unionall(m.sig)
    n_fixed = 0
    for j in 2:length(sig.parameters)  # drop the function (or type) itself
        vararg = _vararg_info(sig.parameters[j])
        if isnothing(vararg)
            n_fixed += 1
        else
            (_, n) = vararg
            if isa(n, Int)
                n_fixed += n
            else
                # unbounded Vararg (or Vararg with unknown count): any number
                # of remaining arguments is accepted
                return n_args >= n_fixed
            end
        end
    end
    return n_args == n_fixed
end


"""
    _param_type_at(m::Method, i::Int)

Return the candidate parameter type of method `m` at positional argument
position `i`, or `nothing` if the method does not cover that position.
"""
function _param_type_at(m::Method, i::Int)
    sig = Base.unwrap_unionall(m.sig)
    pos = 0  # number of positional arguments covered so far
    for j in 2:length(sig.parameters)
        p = sig.parameters[j]
        vararg = _vararg_info(p)
        if isnothing(vararg)
            pos += 1
            if pos == i
                return p
            end
        else
            (T, n) = vararg
            if isa(n, Int)
                if pos < i <= pos + n
                    return T
                end
                pos += n
            else
                # unbounded Vararg covers all remaining positions
                return i > pos ? T : nothing
            end
        end
    end
    return nothing
end


"""
    _safe_isa(x, T)

Return `isa(x, T)`, or `false` if the check throws (e.g. for parameter types
containing free `TypeVar`s).
"""
_safe_isa(x, T) = try
    isa(x, T)
catch
    false
end


"""
    _method_signature_string(m::Method)

Render the positional argument signature of method `m` as a string, using
argument names where available.
"""
function _method_signature_string(m::Method)
    try
        sig = Base.unwrap_unionall(m.sig)
        arg_names = Base.method_argnames(m)
        parts = String[]
        for j in 2:length(sig.parameters)
            p = sig.parameters[j]
            name = j <= length(arg_names) ? string(arg_names[j]) : "arg$(j - 1)"
            vararg = _vararg_info(p)
            if isnothing(vararg)
                push!(parts, string(name, "::", string(p)))
            else
                (T, n) = vararg
                push!(parts, string(name, "::", string(T), isa(n, Int) ? "" : "..."))
            end
        end
        return "(" * join(parts, ", ") * ")"
    catch
        return string(m.sig)
    end
end


"""
    _validate_constructor_keys(func, func_name::String, arg_dict::AbstractDict)

Check that the keys of `arg_dict` are field names of the struct type `func`.
Throw an `ArgumentError` listing expected and received keys if unknown keys
are found.

Function constructors are skipped: their Julia argument names may not match
serialised dict keys. Non-struct types (e.g. primitive types such as `@enum`
constructors) are skipped as well.
"""
function _validate_constructor_keys(func, func_name::String, arg_dict::AbstractDict)
    f = func
    while isa(f, UnionAll)
        f = f.body
    end
    if !(isa(f, DataType) && isstructtype(f))
        return
    end
    expected = Set(string.(fieldnames(f)))
    received = Set(string.(keys(arg_dict)))
    unknown = sort!(collect(setdiff(received, expected)))
    if !isempty(unknown)
        throw(ArgumentError(
            "deserialise_object: unknown key(s) " * string(unknown) *
            " for struct constructor '" * func_name * "'. " *
            "Expected keys are the field names " * string(sort!(collect(expected))) *
            ", received keys " * string(sort!(collect(received))) * ". " *
            "Set the keyword argument validate_keys=false to disable this check.",
        ))
    end
    return
end


"""
    _check_constructor_arity(func, func_name::String, n_args::Int)

Check that `func` has at least one method accepting `n_args` positional
arguments. Throw an `ArgumentError` listing the available method signatures
otherwise.

If `func` cannot be inspected (e.g. it is not callable), or if method
reflection fails unexpectedly, the check is skipped and the constructor call
itself produces the appropriate error.
"""
function _check_constructor_arity(func, func_name::String, n_args::Int)
    local method_list
    try
        method_list = collect(methods(func))
    catch
        return
    end
    isempty(method_list) && return
    local matched
    try
        matched = any(m -> _method_accepts_nargs(m, n_args), method_list)
    catch
        return
    end
    if !matched
        signatures = join(
            ("    " * func_name * _method_signature_string(m) for m in method_list),
            "\n",
        )
        throw(ArgumentError(
            "deserialise_object: constructor '" * func_name * "' received " *
            string(n_args) * " positional argument(s), but no method with matching " *
            "arity exists. Available method signatures:\n" * signatures,
        ))
    end
    return
end


"""
    _coerce_numeric_args(func, args::Vector)

Coerce `Integer` arguments in `args` to `Float64` where required for dispatch.

For each argument position, candidate parameter types are collected from all
methods of `func` whose arity matches `length(args)`. An argument is left
unchanged if any candidate type accepts it as-is. Otherwise, if the argument
is an `Integer` (but not a `Bool`), it is replaced by `Float64(arg)` provided
that the conversion is lossless and at least one candidate type accepts the
converted value. This addresses JSON payloads in which integral floats
round-trip as integers and would otherwise fail dispatch with a `MethodError`.
"""
function _coerce_numeric_args(func, args::Vector)
    local method_list
    try
        method_list = collect(methods(func))
    catch
        return args
    end
    n_args = length(args)
    local matching
    try
        matching = filter(m -> _method_accepts_nargs(m, n_args), method_list)
    catch
        return args
    end
    isempty(matching) && return args
    coerced = copy(args)
    for i in 1:n_args
        arg = coerced[i]
        # Bool <: Integer, but coercing true/false to 1.0/0.0 would mask errors
        if !(isa(arg, Integer) && !isa(arg, Bool))
            continue
        end
        candidates = Any[]
        for m in matching
            T = _param_type_at(m, i)
            if !isnothing(T)
                push!(candidates, T)
            end
        end
        isempty(candidates) && continue
        # leave the argument unchanged if any candidate parameter type
        # accepts it as-is
        if any(T -> _safe_isa(arg, T), candidates)
            continue
        end
        replacement = Float64(arg)
        # coerce only losslessly, and only if the converted value would be
        # accepted by at least one candidate type (i.e. the original call
        # would otherwise fail with a MethodError)
        if replacement == arg && any(T -> _safe_isa(replacement, T), candidates)
            coerced[i] = replacement
        end
    end
    return coerced
end


"""
    deserialise_object(
        o::OrderedDict,
        d::Union{AbstractDict, Nothing} = nothing;
        validate_keys::Bool = true,
        coerce_numbers::Bool = true,
    )

De-serialise objects.

Caution, this method bares the potential risk of code injection.

Constructor arguments are validated and coerced before the constructor call:
 - The number of positional arguments is always checked against the methods
   of the constructor; an informative error listing the available method
   signatures is thrown on mismatch (previously a raw `MethodError`).
 - With `validate_keys=true`, the dict keys of struct constructors are checked
   against the field names of the struct type; unknown keys throw an
   `ArgumentError`. Function constructors and non-struct types (e.g. `@enum`)
   are exempt. Set `validate_keys=false` to disable this check.
 - With `coerce_numbers=true`, `Integer` arguments are converted to `Float64`
   when they would otherwise be rejected by all candidate parameter types but
   the converted value would be accepted (e.g. JSON payloads where `0` and
   `0.0` are indistinguishable). Set `coerce_numbers=false` to disable this
   coercion.
"""
function deserialise_object(
    o::OrderedDict,
    d::Union{AbstractDict, Nothing} = nothing;
    validate_keys::Bool = true,
    coerce_numbers::Bool = true,
)
    @assert haskey(o, "typename")
    @assert haskey(o, "constructor")
    func_name = o["constructor"]
    @assert isa(func_name, AbstractString)
    @assert func_name in _eligible_func_names
    #
    func = eval(Meta.parse(func_name))
    arg_dict = OrderedDict(o)
    delete!(arg_dict, "typename")
    delete!(arg_dict, "constructor")
    kwargs = ()
    if haskey(arg_dict, "kwargs")
        kwarg_dict = arg_dict["kwargs"]
        @assert isa(kwarg_dict, AbstractDict)
        symbols = (Symbol(key) for key in keys(kwarg_dict))
        kwargs = (
            s => deserialise(v, d; validate_keys = validate_keys, coerce_numbers = coerce_numbers)
            for (s, v) in zip(symbols, values(kwarg_dict))
        )
        delete!(arg_dict, "kwargs")
    end
    #
    if validate_keys
        _validate_constructor_keys(func, string(func_name), arg_dict)
    end
    #
    args = [
        deserialise(arg_dict[key], d; validate_keys = validate_keys, coerce_numbers = coerce_numbers)
        for key in keys(arg_dict)
    ]
    _check_constructor_arity(func, string(func_name), length(args))
    if coerce_numbers
        args = _coerce_numeric_args(func, args)
    end
    #
    obj = func(args...; kwargs...)
    #
    type_name_full = o["typename"]  # should be DiffFusion.[some type]
    @assert !isnothing(match(_type_pattern, type_name_full))
    obj_type = eval(Meta.parse(type_name_full))
    @assert isa(obj, obj_type)
    #
    return obj
end

"""
    deserialise_from_list(
        dict_list::AbstractVector;
        validate_keys::Bool = true,
        coerce_numbers::Bool = true,
    )

De-serialise a list of objects and capture references.

The keyword arguments `validate_keys` and `coerce_numbers` are passed through
to `deserialise`. See `deserialise_object`.
"""
function deserialise_from_list(
    dict_list::AbstractVector;
    validate_keys::Bool = true,
    coerce_numbers::Bool = true,
)
    obj_dict = OrderedDict{String, Any}()
    for d in dict_list
        obj = deserialise(d, obj_dict; validate_keys = validate_keys, coerce_numbers = coerce_numbers)
        @assert hasproperty(obj, :alias) || haskey(obj, "alias")
        if hasproperty(obj, :alias)
            obj_dict[obj.alias] = obj
        else
            obj_dict[obj["alias"]] = obj
        end
    end
    return obj_dict
end
