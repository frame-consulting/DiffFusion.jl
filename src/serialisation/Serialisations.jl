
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
    if isnothing(m) || length(m) != 3
        throw(ArgumentError(
            "_type_name_long: type name '$s' does not match the expected pattern; " *
            "only types defined in the DiffFusion module can be serialised.",
        ))
    end
    return m[1] * m[2]
end

"""
    _type_name_short(o::Any)

Return type name as string without "DiffFusion....".
"""
function _type_name_short(o::Any)
    s = string(typeof(o))
    m = match(_type_pattern, s)
    if isnothing(m) || length(m) != 3
        throw(ArgumentError(
            "_type_name_short: type name '$s' does not match the expected pattern; " *
            "only types defined in the DiffFusion module can be serialised.",
        ))
    end
    return m[2]
end

"""
    serialise_struct(o::Any)

Create a dictionary from an arbitrary struct object.

Only structs defined in the DiffFusion module can be serialised, since
de-serialisation resolves constructors by name within DiffFusion.
"""
function serialise_struct(o::Any)
    T = typeof(o)
    if !isstructtype(T)
        throw(ArgumentError(
            "serialise_struct: expected a struct type, received $T.",
        ))
    end
    if parentmodule(T) !== DiffFusion
        throw(ArgumentError(
            "serialise_struct: cannot serialise object of type $T from module " *
            "$(parentmodule(T)); only types defined in the DiffFusion module " *
            "can be serialised (de-serialisation resolves constructors by name " *
            "in the DiffFusion module).",
        ))
    end
    d = OrderedDict{String, Any}()
    try
        d["typename"] = _type_name_long(o)
        d["constructor"] = _type_name_short(o)
        for name in propertynames(o)
            d[string(name)] = serialise(getfield(o, name))
        end
    catch e
        error("Failed to serialise struct of type $(typeof(o)): $(sprint(showerror, e))")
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
        error("Method serialise needs to be implemented for non-struct type $(typeof(o)).")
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
    serialise(o::Bool)

Serialise Bool.
"""
serialise(o::Bool) = o


"""
    serialise(o::ModelValue)

Serialise ModelValue (Number).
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
    serialise(o::Enum)

Serialise an enumeration object, e.g. BenchmarkTimesScaling, PathInterpolation
or SwaptionSettlement.

Only enumerations defined in the DiffFusion module can be serialised, since
de-serialisation resolves constructors by name within DiffFusion.
"""
function serialise(o::Enum)
    T = typeof(o)
    if parentmodule(T) !== DiffFusion
        throw(ArgumentError(
            "serialise: enumeration $T is defined in module $(parentmodule(T)), but " *
            "only enumerations defined in DiffFusion can be serialised " *
            "(de-serialisation resolves constructors by name in the DiffFusion module).",
        ))
    end
    d = OrderedDict{String, Any}()
    d["typename"]    = _type_name_long(o)
    d["constructor"] = _type_name_short(o)
    d["enumeration"] = Integer(o)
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
        if isnothing(d)
            throw(ArgumentError(
                "deserialise: cannot resolve reference key $(dict_key) without a repository dictionary.",
            ))
        end
        if !haskey(d, dict_key)
            throw(ArgumentError(
                "deserialise: cannot resolve reference key $(dict_key) because it is not present in the repository dictionary.",
            ))
        end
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

Inspect a method signature parameter `p`. Return the element type `T` if `p`
is a `Vararg` parameter, or `nothing` if `p` is a regular (fixed-arity)
parameter type.

`Vararg` parameters appear in method signatures as `Core.TypeofVararg` values
(with field `T`), possibly wrapped in `UnionAll`, which is unwrapped before
inspection. `Vararg{T, N}` with known `N` never appears in a signature: it is
expanded into `N` separate parameters of the signature tuple. Unbounded
`Vararg{T}` and `Vararg{T, N}` with unknown `N` both accept any number of
remaining arguments and are treated alike. Note that `UnionAll` parameter
types such as `AbstractVector` or `AbstractMatrix` are NOT varargs and must
not be treated as such.
"""
function _vararg_info(p)
    q = p
    while isa(q, UnionAll)
        q = q.body
    end
    if isa(q, Core.TypeofVararg)
        return q.T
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
        if isnothing(_vararg_info(sig.parameters[j]))
            n_fixed += 1
        else
            # unbounded Vararg (including Vararg{T, N} with unknown N): any
            # number of remaining arguments is accepted
            return n_args >= n_fixed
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
        T = _vararg_info(p)
        if isnothing(T)
            pos += 1
            if pos == i
                return p
            end
        else
            # unbounded Vararg covers all remaining positions
            return i > pos ? T : nothing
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
    sig = Base.unwrap_unionall(m.sig)
    arg_names = Base.method_argnames(m)
    parts = String[]
    for j in 2:length(sig.parameters)
        p = sig.parameters[j]
        name = j <= length(arg_names) ? string(arg_names[j]) : "arg$(j - 1)"
        T = _vararg_info(p)
        if isnothing(T)
            push!(parts, string(name, "::", string(p)))
        else
            push!(parts, string(name, "::", string(T), "..."))
        end
    end
    return "(" * join(parts, ", ") * ")"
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

Method reflection is only well-defined for functions and types. Anything else
(e.g. a constant named as constructor) is skipped and left to the constructor
call, which produces the appropriate error.
"""
function _check_constructor_arity(func, func_name::String, n_args::Int)
    # Method reflection is only well-defined for functions and types.
    # Anything else (e.g. a constant named as constructor) is left to the
    # constructor call, which produces the appropriate error.
    if !(func isa Function || func isa Type)
        return
    end
    method_list = collect(methods(func))
    isempty(method_list) && return
    if !any(m -> _method_accepts_nargs(m, n_args), method_list)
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
    # Method reflection is only well-defined for functions and types.
    # Anything else (e.g. a constant named as constructor) is left to the
    # constructor call, which produces the appropriate error.
    if !(func isa Function || func isa Type)
        return args
    end
    method_list = collect(methods(func))
    n_args = length(args)
    matching = filter(m -> _method_accepts_nargs(m, n_args), method_list)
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
 - Malformed payloads (missing or invalid `typename`, `constructor` or
   `kwargs` entries, unknown constructor names, or a constructor result that
   does not match the declared `typename`) throw an `ArgumentError`.
"""
function deserialise_object(
    o::OrderedDict,
    d::Union{AbstractDict, Nothing} = nothing;
    validate_keys::Bool = true,
    coerce_numbers::Bool = true,
)
    if !haskey(o, "typename")
        throw(ArgumentError("deserialise_object: payload is missing the 'typename' key."))
    end
    if !haskey(o, "constructor")
        throw(ArgumentError("deserialise_object: payload is missing the 'constructor' key."))
    end
    func_name = o["constructor"]
    if !isa(func_name, AbstractString)
        throw(ArgumentError(
            "deserialise_object: 'constructor' must be a string, " *
            "received a value of type $(typeof(func_name)).",
        ))
    end
    if !(func_name in _eligible_func_names)
        throw(ArgumentError(
            "deserialise_object: unknown constructor '$func_name'. " *
            "The constructor must be the name of a function or type defined in " *
            "the DiffFusion module, since de-serialisation resolves constructors " *
            "by name.",
        ))
    end
    #
    func = eval(Meta.parse(func_name))
    arg_dict = OrderedDict(o)
    delete!(arg_dict, "typename")
    delete!(arg_dict, "constructor")
    kwargs = ()
    if haskey(arg_dict, "kwargs")
        kwarg_dict = arg_dict["kwargs"]
        if !isa(kwarg_dict, AbstractDict)
            throw(ArgumentError(
                "deserialise_object: 'kwargs' must be a dictionary, " *
                "received a value of type $(typeof(kwarg_dict)).",
            ))
        end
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
    if !isa(type_name_full, AbstractString) ||
        isnothing(match(_type_pattern, type_name_full))
        throw(ArgumentError(
            "deserialise_object: invalid 'typename' $(repr(type_name_full)); " *
            "expected a DiffFusion type name such as 'DiffFusion.ZeroCurve'.",
        ))
    end
    obj_type = eval(Meta.parse(type_name_full))
    if !isa(obj, obj_type)
        throw(ArgumentError(
            "deserialise_object: constructor '$func_name' returned an object of type " *
            "$(typeof(obj)), which does not match the declared 'typename' " *
            "'$type_name_full'.",
        ))
    end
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

The alias of each de-serialised object is resolved from its `alias`
property, an `alias` dictionary key, or the `alias(obj)` interface
function, in this order. Objects for which no alias can be determined
throw an `ArgumentError`.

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
        if hasproperty(obj, :alias)
            obj_alias = obj.alias
        elseif obj isa AbstractDict && haskey(obj, "alias")
            obj_alias = obj["alias"]
        elseif applicable(alias, obj)
            obj_alias = alias(obj)
        else
            throw(ArgumentError(
                "deserialise_from_list: cannot determine an alias for the de-serialised " *
                "object of type $(typeof(obj)); expected an 'alias' property, an 'alias' " *
                "dictionary key, or an alias(obj) method.",
            ))
        end
        obj_dict[obj_alias] = obj
    end
    return obj_dict
end
