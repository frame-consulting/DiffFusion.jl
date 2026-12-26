
using DiffFusion
using Distributed
using OrderedCollections
using Test

# Test-local methods with vararg parameters, used to test the vararg handling
# of the serialisation validation helpers directly. No constructor reachable
# via deserialise_object has an unexpanded vararg parameter.
_serialisation_test_vararg(x::Int, ys::Float64...) = (x, ys)
_serialisation_test_vararg_any(ys...) = ys

@testset "Test object (de-)serialisation" begin
    
    @testset "Test object with args." begin
        d = OrderedDict{String, Any}(
            "typename" => "DiffFusion.FlatForward",
            "constructor" => "flat_forward",
            "alias" => "USD",
            "rate" => 0.03,
        )
        obj = DiffFusion.deserialise(d)
        @test obj == DiffFusion.FlatForward("USD", 0.03)
        d2 = DiffFusion.serialise(obj)
        d2_ref = OrderedDict{String, Any}(
            "typename" => "DiffFusion.FlatForward",
            "constructor" => "FlatForward",
            "alias" => "USD",
            "rate" => 0.03,
        )
        @test d2 == d2_ref
        obj2 = DiffFusion.deserialise(d2)
        @test obj2 == obj
    end


    ch_full = DiffFusion.correlation_holder("Full")
    #
    DiffFusion.set_correlation!(ch_full, "EUR_f_1", "EUR_f_2", 0.8)
    DiffFusion.set_correlation!(ch_full, "EUR_f_2", "EUR_f_3", 0.8)
    DiffFusion.set_correlation!(ch_full, "EUR_f_1", "EUR_f_3", 0.5)
    #
    DiffFusion.set_correlation!(ch_full, "USD_f_1", "USD_f_2", 0.50)
    #
    DiffFusion.set_correlation!(ch_full, "EUR-USD_x", "EUR_f_1", -0.30)
    DiffFusion.set_correlation!(ch_full, "EUR-USD_x", "EUR_f_2", -0.30)
    DiffFusion.set_correlation!(ch_full, "EUR-USD_x", "EUR_f_3", -0.30)
    #
    DiffFusion.set_correlation!(ch_full, "EUR-USD_x", "USD_f_1", -0.20)
    DiffFusion.set_correlation!(ch_full, "EUR-USD_x", "USD_f_2", -0.20)
    #
    DiffFusion.set_correlation!(ch_full, "USD_f_1", "EUR_f_1", 0.30)
    DiffFusion.set_correlation!(ch_full, "USD_f_2", "EUR_f_2", 0.30)
    #
    DiffFusion.set_correlation!(ch_full, "EUR-USD_x", "SXE50_x", 0.70)
    
    setup_models(ch) = begin
        sigma_fx = DiffFusion.flat_volatility("EUR-USD", 0.15)
        fx_model = DiffFusion.lognormal_asset_model("EUR-USD", sigma_fx, ch, nothing)
    
        sigma_fx = DiffFusion.flat_volatility("SXE50", 0.10)
        eq_model = DiffFusion.lognormal_asset_model("SXE50-EUR", sigma_fx, ch, fx_model)
    
        delta_dom = DiffFusion.flat_parameter([ 1., 7., 15. ])
        chi_dom = DiffFusion.flat_parameter([ 0.01, 0.10, 0.30 ])
        times_dom =  [ 0. ]
        values_dom = [ 50. 60. 70. ]' * 1.0e-4
        sigma_f_dom = DiffFusion.backward_flat_volatility("USD",times_dom,values_dom)
        hjm_model_dom = DiffFusion.gaussian_hjm_model("USD",delta_dom,chi_dom,sigma_f_dom,ch,nothing)
    
        delta_for = DiffFusion.flat_parameter([ 1., 10. ])
        chi_for = DiffFusion.flat_parameter([ 0.01, 0.15 ])
        times_for =  [ 0. ]
        values_for = [ 80. 90. ]' * 1.0e-4
        sigma_f_for = DiffFusion.backward_flat_volatility("EUR",times_for,values_for)
        hjm_model_for = DiffFusion.gaussian_hjm_model("EUR",delta_for,chi_for,sigma_f_for,ch,fx_model)
    
        return [ hjm_model_dom, fx_model, hjm_model_for, eq_model ]
    end
    
    hybrid_model_full = DiffFusion.simple_model("Std", setup_models(ch_full))


    @testset "Test object with kwargs" begin
        model = hybrid_model_full
        ch = ch_full
        repository = Dict{String, Any}(
            DiffFusion.alias(model) => model,
            DiffFusion.alias(ch) => ch,
            "true" => true,
            "false" => false,
            "SobolBrownianIncrements" => DiffFusion.sobol_brownian_increments
        )
        # println(keys(repository))
        #
        d = OrderedDict{String, Any}(
            "typename" => "DiffFusion.Simulation",
            "constructor" => "simple_simulation",
            "model" => "{Std}",
            "ch" => "{Full}",
            "times" => [ 0.0, 2.0, 4.0, 6.0, 8.0, 10.0 ],
            "n_paths" => 2^10,
            "kwargs" => OrderedDict{String, Any}(
                "with_progress_bar" => "{false}",
                "brownian_increments" => "{SobolBrownianIncrements}",
            ),
        )
        obj = DiffFusion.deserialise(d, repository)
        obj_ref = DiffFusion.simple_simulation(
            model,
            ch,
            [ 0.0, 2.0, 4.0, 6.0, 8.0, 10.0 ],
            2^10;
            with_progress_bar = false,
            brownian_increments = DiffFusion.sobol_brownian_increments,
        )
        @test obj.X == obj_ref.X
    end


    @testset "Test object with remote calls" begin
        model = hybrid_model_full
        ch = ch_full
        future_model = remotecall(()-> model, workers()[1])
        future_ch = remotecall(()-> ch, workers()[1])
        repository = Dict{String, Any}(
            DiffFusion.alias(model) => future_model,
            DiffFusion.alias(ch) => future_ch,
            "true" => true,
            "false" => false,
            "SobolBrownianIncrements" => DiffFusion.sobol_brownian_increments
        )
        # println(keys(repository))
        #
        d = OrderedDict{String, Any}(
            "typename" => "DiffFusion.Simulation",
            "constructor" => "simple_simulation",
            "model" => "{Std}",
            "ch" => "{Full}",
            "times" => [ 0.0, 2.0, 4.0, 6.0, 8.0, 10.0 ],
            "n_paths" => 2^10,
            "kwargs" => OrderedDict{String, Any}(
                "with_progress_bar" => "{false}",
                "brownian_increments" => "{SobolBrownianIncrements}",
            ),
        )
        obj = DiffFusion.deserialise(d, repository)
        obj_ref = DiffFusion.simple_simulation(
            model,
            ch,
            [ 0.0, 2.0, 4.0, 6.0, 8.0, 10.0 ],
            2^10;
            with_progress_bar = false,
            brownian_increments = DiffFusion.sobol_brownian_increments,
        )
        @test obj.X == obj_ref.X
    end

    @testset "Test deserialise_object validation and coercion." begin
        #
        # Valid payloads are unaffected by validation and coercion.
        #
        d = OrderedDict{String, Any}(
            "typename" => "DiffFusion.FixedRateCoupon",
            "constructor" => "FixedRateCoupon",
            "pay_time" => 1.0,
            "fixed_rate" => 0.03,
            "year_fraction" => 0.5,
            "first_time" => "nothing",
        )
        obj = DiffFusion.deserialise(d)
        @test obj.pay_time == 1.0
        @test obj.fixed_rate == 0.03
        @test obj.year_fraction == 0.5
        @test isnothing(obj.first_time)
        #
        # Parametric (UnionAll) struct constructor.
        #
        d = OrderedDict{String, Any}(
            "typename" => "DiffFusion.ForwardFlatParameter",
            "constructor" => "ForwardFlatParameter",
            "alias" => "USD",
            "times" => [ 1.0, 2.0, 5.0 ],
            "values" => [ [ 50.0, 60.0, 70.0 ], [ 50.0, 50.0, 50.0 ], [ 30.0, 20.0, 40.0 ] ],
        )
        obj = DiffFusion.deserialise(d)
        obj_ref = DiffFusion.forward_flat_parameter(
            "USD",
            [ 1.0, 2.0, 5.0 ],
            [ 50.0 60.0 70.0; 50.0 50.0 50.0; 30.0 20.0 40.0 ],
        )
        @test string(obj) == string(obj_ref)
        #
        # Function constructors are exempt from key validation.
        #
        d = OrderedDict{String, Any}(
            "typename" => "DiffFusion.FlatForward",
            "constructor" => "flat_forward",
            "alias" => "USD",
            "rate" => 0.03,
        )
        @test DiffFusion.deserialise(d) == DiffFusion.FlatForward("USD", 0.03)
        #
        # Non-struct types (here an @enum) are exempt from key validation.
        #
        d = OrderedDict{String, Any}(
            "typename" => "DiffFusion.BenchmarkTimesScaling",
            "constructor" => "BenchmarkTimesScaling",
            "enumeration" => 1,
        )
        @test DiffFusion.deserialise(d) == DiffFusion.ZeroRateScaling
        #
        # Unknown key names for struct constructors throw an informative error.
        #
        d = OrderedDict{String, Any}(
            "typename" => "DiffFusion.FixedRateCoupon",
            "constructor" => "FixedRateCoupon",
            "pay_time" => 1.0,
            "rate" => 0.03,  # wrong key, expected fixed_rate
            "year_fraction" => 0.5,
            "first_time" => "nothing",
        )
        err = try
            DiffFusion.deserialise(d)
            nothing
        catch e
            e
        end
        @test isa(err, ArgumentError)
        @test occursin("rate", string(err))
        @test occursin("fixed_rate", string(err))
        #
        # The same applies to parametric struct constructors.
        #
        d = OrderedDict{String, Any}(
            "typename" => "DiffFusion.ForwardFlatParameter",
            "constructor" => "ForwardFlatParameter",
            "alias" => "USD",
            "times" => [ 1.0, 2.0, 5.0 ],
            "value" => [ [ 50.0, 60.0, 70.0 ] ],  # wrong key, expected values
        )
        @test_throws ArgumentError DiffFusion.deserialise(d)
        #
        # Key validation can be disabled, restoring previous behaviour.
        #
        d = OrderedDict{String, Any}(
            "typename" => "DiffFusion.FixedRateCoupon",
            "constructor" => "FixedRateCoupon",
            "pay_time" => 1.0,
            "rate" => 0.03,
            "year_fraction" => 0.5,
            "first_time" => "nothing",
        )
        obj = DiffFusion.deserialise(d; validate_keys = false)
        @test obj.fixed_rate == 0.03
        #
        # Key validation propagates to nested objects (dicts and vectors).
        #
        d_inner = OrderedDict{String, Any}(
            "typename" => "DiffFusion.FixedRateCoupon",
            "constructor" => "FixedRateCoupon",
            "pay_time" => 1.0,
            "rate" => 0.03,
            "year_fraction" => 0.5,
            "first_time" => "nothing",
        )
        d_outer = OrderedDict{String, Any}( "coupon" => d_inner )
        @test_throws ArgumentError DiffFusion.deserialise(d_outer)
        obj = DiffFusion.deserialise(d_outer; validate_keys = false)
        @test obj["coupon"].fixed_rate == 0.03
        @test_throws ArgumentError DiffFusion.deserialise([ d_inner ])
        obj = DiffFusion.deserialise([ d_inner ]; validate_keys = false)
        @test obj[1].fixed_rate == 0.03
        #
        # A missing positional argument throws an error naming the expected
        # method signatures (previously a raw MethodError).
        #
        d = OrderedDict{String, Any}(
            "typename" => "DiffFusion.ForwardFlatParameter",
            "constructor" => "forward_flat_parameter",
            "times" => [ 0.0, 1.0 ],
            "values" => [ 0.03, 0.04 ],
        )
        err = try
            DiffFusion.deserialise(d)
            nothing
        catch e
            e
        end
        @test isa(err, ArgumentError)
        @test occursin("received 2 positional argument", string(err))
        @test occursin("alias::String", string(err))
        @test occursin("forward_flat_parameter", string(err))
        #
        # Integer arguments for Float64-typed parameters are coerced to Float64
        # when the original call would otherwise fail dispatch (e.g. JSON
        # payloads where 0 and 0.0 are indistinguishable).
        #
        d = OrderedDict{String, Any}(
            "typename" => "Vector{Float64}",
            "constructor" => "collateral_call_times",
            "Δt" => 0.25,
            "first_call_time" => 1,
            "last_call_time" => 5,
        )
        obj = DiffFusion.deserialise(d)
        @test obj == DiffFusion.collateral_call_times(0.25, 1.0, 5.0)
        @test isa(obj, Vector{Float64})
        #
        # Coercion can be disabled, restoring the previous MethodError.
        #
        @test_throws MethodError DiffFusion.deserialise(d; coerce_numbers = false)
        #
        # Integer arguments accepted by a candidate parameter type are left
        # unchanged (here ModelValue = Number accepts integers as-is).
        #
        d = OrderedDict{String, Any}(
            "typename" => "DiffFusion.FixedRateCoupon",
            "constructor" => "FixedRateCoupon",
            "pay_time" => 1.0,
            "fixed_rate" => 3,
            "year_fraction" => 0.5,
            "first_time" => "nothing",
        )
        obj = DiffFusion.deserialise(d)
        @test obj.fixed_rate == 3
        @test isa(obj.fixed_rate, Int)
        #
        # Malformed payloads throw informative ArgumentErrors (previously
        # cryptic AssertionErrors).
        #
        # Missing 'typename' key (direct deserialise_object call, since
        # deserialise treats dicts without 'typename' as plain dictionaries).
        d = OrderedDict{String, Any}("constructor" => "flat_forward")
        @test_throws ArgumentError DiffFusion.deserialise_object(d)
        #
        # Missing 'constructor' key.
        d = OrderedDict{String, Any}("typename" => "DiffFusion.FlatForward")
        @test_throws ArgumentError DiffFusion.deserialise(d)
        #
        # 'constructor' is not a string.
        d = OrderedDict{String, Any}(
            "typename" => "DiffFusion.FlatForward",
            "constructor" => 42,
        )
        @test_throws ArgumentError DiffFusion.deserialise(d)
        #
        # Unknown constructor name.
        d = OrderedDict{String, Any}(
            "typename" => "DiffFusion.FlatForward",
            "constructor" => "non_existing_constructor",
        )
        err = try
            DiffFusion.deserialise(d)
            nothing
        catch e
            e
        end
        @test isa(err, ArgumentError)
        @test occursin("non_existing_constructor", sprint(showerror, err))
        #
        # 'kwargs' is not a dictionary.
        d = OrderedDict{String, Any}(
            "typename" => "DiffFusion.FlatForward",
            "constructor" => "flat_forward",
            "alias" => "USD",
            "rate" => 0.03,
            "kwargs" => 42,
        )
        @test_throws ArgumentError DiffFusion.deserialise(d)
        #
        # Invalid 'typename'.
        d = OrderedDict{String, Any}(
            "typename" => "Not A Type",
            "constructor" => "flat_forward",
            "alias" => "USD",
            "rate" => 0.03,
        )
        @test_throws ArgumentError DiffFusion.deserialise(d)
        #
        # Constructor result does not match the declared 'typename'.
        d = OrderedDict{String, Any}(
            "typename" => "DiffFusion.ZeroCurve",
            "constructor" => "flat_forward",
            "alias" => "USD",
            "rate" => 0.03,
        )
        err = try
            DiffFusion.deserialise(d)
            nothing
        catch e
            e
        end
        @test isa(err, ArgumentError)
        @test occursin("FlatForward", sprint(showerror, err))
    end

    @testset "Test serialisation validation helpers." begin
        m_vararg = first(methods(_serialisation_test_vararg))
        m_vararg_any = first(methods(_serialisation_test_vararg_any))
        m_fixed = first(methods(DiffFusion.collateral_call_times))
        #
        # _vararg_info returns the element type of vararg parameters and
        # nothing for regular parameter types (incl. UnionAll types).
        sig_vararg = Base.unwrap_unionall(m_vararg.sig)
        @test DiffFusion._vararg_info(sig_vararg.parameters[2]) === nothing
        @test DiffFusion._vararg_info(sig_vararg.parameters[3]) == Float64
        @test DiffFusion._vararg_info(Int) === nothing
        @test DiffFusion._vararg_info(AbstractVector) === nothing
        #
        # _method_accepts_nargs with unbounded varargs.
        @test DiffFusion._method_accepts_nargs(m_vararg, 1)
        @test DiffFusion._method_accepts_nargs(m_vararg, 4)
        @test !DiffFusion._method_accepts_nargs(m_vararg, 0)
        @test DiffFusion._method_accepts_nargs(m_vararg_any, 0)
        @test DiffFusion._method_accepts_nargs(m_vararg_any, 7)
        @test DiffFusion._method_accepts_nargs(m_fixed, 3)
        @test !DiffFusion._method_accepts_nargs(m_fixed, 2)
        #
        # _param_type_at incl. vararg positions and uncovered positions.
        @test DiffFusion._param_type_at(m_vararg, 1) == Int
        @test DiffFusion._param_type_at(m_vararg, 2) == Float64
        @test DiffFusion._param_type_at(m_vararg, 9) == Float64
        @test DiffFusion._param_type_at(m_fixed, 3) == Float64
        @test DiffFusion._param_type_at(m_fixed, 4) === nothing
        #
        # _method_signature_string renders vararg parameters.
        @test occursin("ys::Float64...", DiffFusion._method_signature_string(m_vararg))
        #
        # _safe_isa returns false when the isa check throws.
        @test DiffFusion._safe_isa(1.0, Float64)
        @test !DiffFusion._safe_isa(1.0, String)
        @test !DiffFusion._safe_isa(1, 42)
        #
        # Constructors that are neither functions nor types are left to the
        # constructor call.
        @test DiffFusion._check_constructor_arity(42, "answer", 1) === nothing
        @test DiffFusion._coerce_numeric_args(42, Any[1]) == Any[1]
        #
        # Type name helpers reject type names that do not match the expected
        # pattern (previously a cryptic AssertionError). "Float64" contains
        # digits and thus does not match the pattern.
        @test_throws ArgumentError DiffFusion._type_name_long(1.5)
        @test_throws ArgumentError DiffFusion._type_name_short(1.5)
        @test DiffFusion._type_name_long(DiffFusion.FlatForward("USD", 0.03)) == "DiffFusion.FlatForward"
        @test DiffFusion._type_name_short(DiffFusion.FlatForward("USD", 0.03)) == "FlatForward"
        #
        # serialise_struct requires a struct type.
        @test_throws ArgumentError DiffFusion.serialise_struct(1.5)
        #
        # The original error cause is preserved when a field of a DiffFusion
        # struct fails to serialise (here the DataType field of a payoff,
        # which cannot be serialised because DataType is defined in Core).
        cr = DiffFusion.CompoundedRate(1.0, 2.0, 3.0, "EUR")
        err = try
            DiffFusion.serialise(cr)
            nothing
        catch e
            e
        end
        @test isa(err, ErrorException)
        @test occursin("CompoundedRate", sprint(showerror, err))
        @test occursin("DataType", sprint(showerror, err))
        #
        # List entries without an alias throw an informative ArgumentError
        # (previously a cryptic AssertionError).
        d = OrderedDict{String, Any}("key" => "value")
        err = try
            DiffFusion.deserialise_from_list([d])
            nothing
        catch e
            e
        end
        @test isa(err, ArgumentError)
        @test occursin("alias", sprint(showerror, err))
        #
        # Objects without any alias source throw an informative ArgumentError
        # (previously a MethodError from haskey on non-dictionary objects).
        d = OrderedDict{String, Any}(
            "typename" => "DiffFusion.FixedRateCoupon",
            "constructor" => "FixedRateCoupon",
            "pay_time" => 1.0,
            "fixed_rate" => 0.03,
            "year_fraction" => 0.5,
            "first_time" => "nothing",
        )
        @test_throws ArgumentError DiffFusion.deserialise_from_list([d])
    end

end