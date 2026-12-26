
using DiffFusion
using OrderedCollections
using Test
using YAML

@testset "Serialise and de-serialise models." begin

    _empty_key = DiffFusion._empty_context_key


    ch_one = DiffFusion.correlation_holder("One")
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
        eq_model = DiffFusion.lognormal_asset_model("SXE50", sigma_fx, ch, fx_model)
    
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

    @testset "GaussianHjmModel (de-)serialisation." begin
        models = setup_models(ch_full)
        ref_dict = Dict(
            "EUR-USD" => models[2],
            "One" => ch_one,
            "Full" => ch_full
        )
        #
        s = DiffFusion.serialise(models[1])
        d = OrderedDict(
            "typename" => "DiffFusion.GaussianHjmModel",
            "constructor" => "gaussian_hjm_model",
            "alias" => "USD",
            "delta" => OrderedDict{String, Any}(
                "typename" => "DiffFusion.BackwardFlatParameter",
                "constructor" => "BackwardFlatParameter",
                "alias" => "",
                "times" => [0.0],
                "values" => [[1.0], [7.0], [15.0]],
                ),
            "chi" => OrderedDict{String, Any}(
                "typename" => "DiffFusion.BackwardFlatParameter",
                "constructor" => "BackwardFlatParameter",
                "alias" => "",
                "times" => [0.0],
                "values" => [[0.01], [0.1], [0.3]],
                ),
            "sigma_f" => OrderedDict{String, Any}(
                "typename" => "DiffFusion.BackwardFlatVolatility",
                "constructor" => "BackwardFlatVolatility",
                "alias" => "USD",
                "times" => [0.0],
                "values" => [[0.005], [0.006], [0.007]]
                ),
            "correlation_holder" => "{Full}",
            "quanto_model" => "nothing",
            "scaling_type" => OrderedDict{String, Any}(
                "typename"    => "DiffFusion.BenchmarkTimesScaling",
                "constructor" => "BenchmarkTimesScaling",
                "enumeration" => 0,
                ),
        )
        o = DiffFusion.deserialise(d, ref_dict)
        if VERSION >= v"1.7" # equality tests fail with Julia 1.6
            @test s == d
            @test string(o) == string(models[1])
        end
        #
        s = DiffFusion.serialise(models[3])
        d = OrderedDict(
            "typename" => "DiffFusion.GaussianHjmModel",
            "constructor" => "gaussian_hjm_model",
            "alias" => "EUR",
            "delta" => OrderedDict{String, Any}(
                "typename" => "DiffFusion.BackwardFlatParameter",
                "constructor" => "BackwardFlatParameter",
                "alias" => "",
                "times" => [0.0],
                "values" => [[1.0], [10.0]],
                ),
            "chi" => OrderedDict{String, Any}(
                "typename" => "DiffFusion.BackwardFlatParameter",
                "constructor" => "BackwardFlatParameter",
                "alias" => "",
                "times" => [0.0],
                "values" => [[0.01], [0.15]],
                ),
            "sigma_f" => OrderedDict{String, Any}(
                "typename" => "DiffFusion.BackwardFlatVolatility",
                "constructor" => "BackwardFlatVolatility",
                "alias" => "EUR",
                "times" => [0.0],
                "values" => [[0.008], [0.009000000000000001]],
                ),
            "correlation_holder" => "{Full}",
            "quanto_model" => "{EUR-USD}",
            "scaling_type" => OrderedDict{String, Any}(
                "typename"    => "DiffFusion.BenchmarkTimesScaling",
                "constructor" => "BenchmarkTimesScaling",
                "enumeration" => 0,
                ),
        )
        o = DiffFusion.deserialise(d, ref_dict)
        if VERSION >= v"1.7" # equality tests fail with Julia 1.6
            @test s == d
            @test string(o) == string(models[3])
        end
    end

    @testset "GaussianHjmModel with BenchmarkTimesScaling (de-)serialisation." begin
        models = setup_models(ch_full)
        ref_dict = Dict(
            "EUR-USD" => models[2],
            "One" => ch_one,
            "Full" => ch_full
        )
        #
        d = OrderedDict(
            "typename" => "DiffFusion.GaussianHjmModel",
            "constructor" => "gaussian_hjm_model",
            "alias" => "USD",
            "delta" => OrderedDict{String, Any}(
                "typename" => "DiffFusion.BackwardFlatParameter",
                "constructor" => "BackwardFlatParameter",
                "alias" => "",
                "times" => [0.0],
                "values" => [[1.0], [7.0], [15.0]],
                ),
            "chi" => OrderedDict{String, Any}(
                "typename" => "DiffFusion.BackwardFlatParameter",
                "constructor" => "BackwardFlatParameter",
                "alias" => "",
                "times" => [0.0],
                "values" => [[0.01], [0.1], [0.3]],
                ),
            "sigma_f" => OrderedDict{String, Any}(
                "typename" => "DiffFusion.BackwardFlatVolatility",
                "constructor" => "BackwardFlatVolatility",
                "alias" => "USD",
                "times" => [0.0],
                "values" => [[0.005], [0.006], [0.007]]
                ),
            "correlation_holder" => "{Full}",
            "quanto_model" => "nothing",
            "scaling_type" => OrderedDict{String, Any}(
                "typename"    => "DiffFusion.BenchmarkTimesScaling",
                "constructor" => "BenchmarkTimesScaling",
                "enumeration" => 1,
            ),
        )
        o = DiffFusion.deserialise(d, ref_dict)
        s = DiffFusion.serialise(o)
        if VERSION >= v"1.7" # equality tests fail with Julia 1.6
            @test s == d
        end
        #
        d = OrderedDict(
            "typename" => "DiffFusion.GaussianHjmModel",
            "constructor" => "gaussian_hjm_model",
            "alias" => "EUR",
            "delta" => OrderedDict{String, Any}(
                "typename" => "DiffFusion.BackwardFlatParameter",
                "constructor" => "BackwardFlatParameter",
                "alias" => "",
                "times" => [0.0],
                "values" => [[1.0], [10.0]],
                ),
            "chi" => OrderedDict{String, Any}(
                "typename" => "DiffFusion.BackwardFlatParameter",
                "constructor" => "BackwardFlatParameter",
                "alias" => "",
                "times" => [0.0],
                "values" => [[0.01], [0.15]],
                ),
            "sigma_f" => OrderedDict{String, Any}(
                "typename" => "DiffFusion.BackwardFlatVolatility",
                "constructor" => "BackwardFlatVolatility",
                "alias" => "EUR",
                "times" => [0.0],
                "values" => [[0.008], [0.009000000000000001]],
                ),
            "correlation_holder" => "{Full}",
            "quanto_model" => "{EUR-USD}",
            "quanto_model" => "nothing",
            "scaling_type" => OrderedDict{String, Any}(
                "typename"    => "DiffFusion.BenchmarkTimesScaling",
                "constructor" => "BenchmarkTimesScaling",
                "enumeration" => 2,
            ),
        )
        o = DiffFusion.deserialise(d, ref_dict)
        s = DiffFusion.serialise(o)
        if VERSION >= v"1.7" # equality tests fail with Julia 1.6
            @test s == d
        end
    end

    @testset "QuasiGaussianMultiFactorModel (de-)serialisation" begin
        models = setup_models(ch_full)

        sigma_min = 1.0e-4
        sigma_max = 500. * 1.0e-4
        ou_model = DiffFusion.ornstein_uhlenbeck_model(
            "OU",
            DiffFusion.flat_parameter("", 0.10),   # chi
            DiffFusion.flat_volatility("", 0.20),  # sigma_x
            false,  # exponential_drift
        )

        slope_d_dom = DiffFusion.flat_parameter([ 10., 10., 10. ] .* (-1.e-2) )
        slope_u_dom = DiffFusion.flat_parameter([ 15., 15., 15. ] .* (1.e-2) )
        slope_d_for = DiffFusion.flat_parameter([ 10., 10., ] .* (-1.e-2) )
        slope_u_for = DiffFusion.flat_parameter([ 15., 15., ] .* (1.e-2) )

        qg_model_dom = DiffFusion.quasi_gaussian_multi_factor_model(
            models[1], slope_d_dom, slope_u_dom, sigma_min, sigma_max, ou_model, exp
        )
        qg_model_for = DiffFusion.quasi_gaussian_multi_factor_model(
            models[3], slope_d_for, slope_u_for, sigma_min, sigma_max, nothing, nothing
        )

        ref_dict = Dict(
            "EUR-USD" => models[2],
            "OU" => ou_model,
            "One" => ch_one,
            "Full" => ch_full,
            "exp" => exp,
        )

        s = DiffFusion.serialise(qg_model_dom)
        d = OrderedDict(
            "typename" => "DiffFusion.QuasiGaussianMultiFactorModel",
            "constructor" => "quasi_gaussian_multi_factor_model",
            "alias" => "USD",
            "delta" => OrderedDict{String, Any}(
                "typename" => "DiffFusion.BackwardFlatParameter",
                "constructor" => "BackwardFlatParameter",
                "alias" => "",
                "times" => [0.0],
                "values" => [[1.0], [7.0], [15.0]],
                ),
            "chi" => OrderedDict{String, Any}(
                "typename" => "DiffFusion.BackwardFlatParameter",
                "constructor" => "BackwardFlatParameter",
                "alias" => "",
                "times" => [0.0],
                "values" => [[0.01], [0.1], [0.3]],
                ),
            "sigma_f" => OrderedDict{String, Any}(
                "typename" => "DiffFusion.BackwardFlatVolatility",
                "constructor" => "BackwardFlatVolatility",
                "alias" => "USD",
                "times" => [0.0],
                "values" => [[0.005], [0.006], [0.007]]
                ),
            "slope_d" => OrderedDict{String, Any}(
                "typename" => "DiffFusion.BackwardFlatParameter",
                "constructor" => "BackwardFlatParameter",
                "alias" => "",
                "times" => [0.0],
                "values" => [[-0.1], [-0.1], [-0.1]]
                ),
            "slope_u" => OrderedDict{String, Any}(
                "typename" => "DiffFusion.BackwardFlatParameter",
                "constructor" => "BackwardFlatParameter",
                "alias" => "",
                "times" => [0.0],
                "values" => [[0.15], [0.15], [0.15]]
                ),
            "sigma_min" => 0.0001,
            "sigma_max" => 0.0500,
            "correlation_holder" => "{Full}",
            "quanto_model" => "nothing",
            "scaling_type" => OrderedDict{String, Any}(
                "typename"    => "DiffFusion.BenchmarkTimesScaling",
                "constructor" => "BenchmarkTimesScaling",
                "enumeration" => 0,
            ),
            "volatility_model" => "{OU}",
            "volatility_function" => "{exp}",
        )
        o = DiffFusion.deserialise(d, ref_dict)
        if VERSION >= v"1.7" # equality tests fail with Julia 1.6
            @test s == d
            @test string(o) == string(qg_model_dom)
        end

        s = DiffFusion.serialise(qg_model_for)
        d = OrderedDict(
            "typename" => "DiffFusion.QuasiGaussianMultiFactorModel",
            "constructor" => "quasi_gaussian_multi_factor_model",
            "alias" => "EUR",
            "delta" => OrderedDict{String, Any}(
                "typename" => "DiffFusion.BackwardFlatParameter",
                "constructor" => "BackwardFlatParameter",
                "alias" => "",
                "times" => [0.0],
                "values" => [[1.0], [10.0]],
                ),
            "chi" => OrderedDict{String, Any}(
                "typename" => "DiffFusion.BackwardFlatParameter",
                "constructor" => "BackwardFlatParameter",
                "alias" => "",
                "times" => [0.0],
                "values" => [[0.01], [0.15]],
                ),
            "sigma_f" => OrderedDict{String, Any}(
                "typename" => "DiffFusion.BackwardFlatVolatility",
                "constructor" => "BackwardFlatVolatility",
                "alias" => "EUR",
                "times" => [0.0],
                "values" => [[0.008], [0.009000000000000001]],
                ),
            "slope_d" => OrderedDict{String, Any}(
                "typename" => "DiffFusion.BackwardFlatParameter",
                "constructor" => "BackwardFlatParameter",
                "alias" => "",
                "times" => [0.0],
                "values" => [[-0.1], [-0.1]]
                ),
            "slope_u" => OrderedDict{String, Any}(
                "typename" => "DiffFusion.BackwardFlatParameter",
                "constructor" => "BackwardFlatParameter",
                "alias" => "",
                "times" => [0.0],
                "values" => [[0.15], [0.15]]
                ),
            "sigma_min" => 0.0001,
            "sigma_max" => 0.0500,
            "correlation_holder" => "{Full}",
            "quanto_model" => "{EUR-USD}",
            "scaling_type" => OrderedDict{String, Any}(
                "typename"    => "DiffFusion.BenchmarkTimesScaling",
                "constructor" => "BenchmarkTimesScaling",
                "enumeration" => 0,
            ),
            "volatility_model" => "nothing",
            "volatility_function" => "nothing",
        )
        o = DiffFusion.deserialise(d, ref_dict)
        if VERSION >= v"1.7" # equality tests fail with Julia 1.6
            @test s == d
            @test string(o) == string(qg_model_for)
        end
    end


    @testset "QuasiGaussianShortRateModel (de-)serialisation" begin
        chi = DiffFusion.flat_parameter(0.03)
        sigma_f = DiffFusion.flat_volatility(0.01)
        volatility_function = DiffFusion.GaussianShortRateModelFunction()
        model = DiffFusion.quasi_gaussian_short_rate_model(
            "Std",
            chi,
            sigma_f,
            nothing,
            volatility_function,
        )
        s = DiffFusion.serialise(model)
        d = OrderedDict(
            "typename" => "DiffFusion.QuasiGaussianShortRateModel",
            "constructor" => "quasi_gaussian_short_rate_model",
            "alias" => "Std",
            "chi" => OrderedDict{String, Any}(
                "typename" => "DiffFusion.BackwardFlatParameter",
                "constructor" => "BackwardFlatParameter",
                "alias" => "",
                "times" => [0.0],
                "values" => [[0.03]],
                ),
            "sigma_f" => OrderedDict{String, Any}(
                "typename" => "DiffFusion.BackwardFlatVolatility",
                "constructor" => "BackwardFlatVolatility",
                "alias" => "",
                "times" => [0.0],
                "values" => [[0.01]],
                ),
            "quanto_model" => "nothing",
            "volatility_function" => OrderedDict{String, Any}(
                "typename" => "DiffFusion.GaussianShortRateModelFunction",
                "constructor" => "GaussianShortRateModelFunction",
            ),
        )
        o = DiffFusion.deserialise(d, Dict())
        @test s == d
        @test string(o) == string(model)
        #
        sigma_fx = DiffFusion.flat_volatility("EUR-USD", 0.15)
        fx_model = DiffFusion.lognormal_asset_model("EUR-USD", sigma_fx, ch_one, nothing)
        volatility_function = DiffFusion.CirShortRateModelFunction(
            DiffFusion.flat_forward(0.03),
            0.0001,
        )
        model = DiffFusion.quasi_gaussian_short_rate_model(
            "Std",
            chi,
            sigma_f,
            fx_model,
            volatility_function,
        )
        s = DiffFusion.serialise(model)
        d = OrderedDict(
            "typename" => "DiffFusion.QuasiGaussianShortRateModel",
            "constructor" => "quasi_gaussian_short_rate_model",
            "alias" => "Std",
            "chi" => OrderedDict{String, Any}(
                "typename" => "DiffFusion.BackwardFlatParameter",
                "constructor" => "BackwardFlatParameter",
                "alias" => "",
                "times" => [0.0],
                "values" => [[0.03]],
                ),
            "sigma_f" => OrderedDict{String, Any}(
                "typename" => "DiffFusion.BackwardFlatVolatility",
                "constructor" => "BackwardFlatVolatility",
                "alias" => "",
                "times" => [0.0],
                "values" => [[0.01]],
                ),
            "quanto_model" => "{EUR-USD}",
            "volatility_function" => OrderedDict{String, Any}(
                "typename" => "DiffFusion.CirShortRateModelFunction",
                "constructor" => "CirShortRateModelFunction",
                "ts" => OrderedDict{String, Any}(
                    "typename" => "DiffFusion.FlatForward",
                    "constructor" => "FlatForward",
                    "alias" => "",
                    "rate" => 0.03,
                ),
                "min_value" => 0.0001,
            ),
        )
        o = DiffFusion.deserialise(d, Dict("EUR-USD" => fx_model))
        @test s == d
        @test string(o) == string(model)
    end


    @testset "LognormalAssetModel (de-)serialisation." begin
        models = setup_models(ch_full)
        ref_dict = Dict(
            "EUR-USD" => models[2],
            "One" => ch_one,
            "Full" => ch_full
        )
        #
        s = DiffFusion.serialise(models[2])
        d = OrderedDict(
            "typename" => "DiffFusion.LognormalAssetModel",
            "constructor" => "lognormal_asset_model",
            "alias" => "EUR-USD",
            "sigma_x" => OrderedDict{String, Any}(
                "typename" => "DiffFusion.BackwardFlatVolatility",
                "constructor" => "BackwardFlatVolatility",
                "alias" => "EUR-USD",
                "times" => [0.0],
                "values" => [[0.15]]
                ),
            "correlation_holder" => "{Full}",
            "quanto_model" => "nothing",
        )
        o = DiffFusion.deserialise(d, ref_dict)
        @test s == d
        @test string(o) == string(models[2])
        #
        s = DiffFusion.serialise(models[4])
        d = OrderedDict(
            "typename" => "DiffFusion.LognormalAssetModel",
            "constructor" => "lognormal_asset_model",
            "alias" => "SXE50",
            "sigma_x" => OrderedDict{String, Any}(
                "typename" => "DiffFusion.BackwardFlatVolatility",
                "constructor" => "BackwardFlatVolatility",
                "alias" => "SXE50",
                "times" => [0.0],
                "values" => [[0.1]]
                ),
            "correlation_holder" => "{Full}",
            "quanto_model" => "{EUR-USD}",
        )
        o = DiffFusion.deserialise(d, ref_dict)
        @test s == d
        @test string(o) == string(models[4])
    end

    @testset "CevAssetModel (de-)serialisation." begin
        models = setup_models(ch_full)
        σ = DiffFusion.flat_volatility(0.15)
        γ = DiffFusion.flat_parameter(1.3)
        m = DiffFusion.cev_asset_model("EUR-USD", σ, γ, ch_full, nothing)
        ref_dict = Dict(
            "EUR-USD" => models[2],
            "One" => ch_one,
            "Full" => ch_full
        )
        #
        s = DiffFusion.serialise(m)
        d = OrderedDict(
            "typename" => "DiffFusion.CevAssetModel",
            "constructor" => "cev_asset_model",
            "alias" => "EUR-USD",
            "sigma_x" => OrderedDict{String, Any}(
                "typename" => "DiffFusion.BackwardFlatVolatility",
                "constructor" => "BackwardFlatVolatility",
                "alias" => "",
                "times" => [0.0],
                "values" => [[0.15]]
                ),
            "skew_x" => OrderedDict{String, Any}(
                "typename" => "DiffFusion.BackwardFlatParameter",
                "constructor" => "BackwardFlatParameter",
                "alias" => "",
                "times" => [0.0],
                "values" => [[1.3]]
                ),
                "correlation_holder" => "{Full}",
            "quanto_model" => "nothing",
        )
        o = DiffFusion.deserialise(d, ref_dict)
        @test s == d
        @test string(o) == string(m)
        #
        m = DiffFusion.cev_asset_model("SXE50", σ, γ, ch_full, models[2])
        ref_dict = Dict(
            "EUR-USD" => models[2],
            "One" => ch_one,
            "Full" => ch_full
        )
        s = DiffFusion.serialise(m)
        d = OrderedDict(
            "typename" => "DiffFusion.CevAssetModel",
            "constructor" => "cev_asset_model",
            "alias" => "SXE50",
            "sigma_x" => OrderedDict{String, Any}(
                "typename" => "DiffFusion.BackwardFlatVolatility",
                "constructor" => "BackwardFlatVolatility",
                "alias" => "",
                "times" => [0.0],
                "values" => [[0.15]]
                ),
            "skew_x" => OrderedDict{String, Any}(
                "typename" => "DiffFusion.BackwardFlatParameter",
                "constructor" => "BackwardFlatParameter",
                "alias" => "",
                "times" => [0.0],
                "values" => [[1.3]]
                ),
            "correlation_holder" => "{Full}",
            "quanto_model" => "{EUR-USD}",
        )
        o = DiffFusion.deserialise(d, ref_dict)
        @test s == d
        @test string(o) == string(m)
    end

    @testset "OrnsteinUhlenbeckModel (de-)serialisation." begin
        χ = DiffFusion.flat_parameter(0.50)
        σ = DiffFusion.flat_volatility(0.15)
        m = DiffFusion.ornstein_uhlenbeck_model("OU", χ, σ, false)
        #
        ref_dict = Dict()
        s = DiffFusion.serialise(m)
        d = OrderedDict(
            "typename" => "DiffFusion.OrnsteinUhlenbeckModel",
            "constructor" => "ornstein_uhlenbeck_model",
            "alias" => "OU",
            "chi" => OrderedDict{String, Any}(
                "typename" => "DiffFusion.BackwardFlatParameter",
                "constructor" => "BackwardFlatParameter",
                "alias" => "",
                "times" => [0.0],
                "values" => [[0.50]]
                ),
            "sigma_x" => OrderedDict{String, Any}(
                "typename" => "DiffFusion.BackwardFlatVolatility",
                "constructor" => "BackwardFlatVolatility",
                "alias" => "",
                "times" => [0.0],
                "values" => [[0.15]]
                ),
            "exponential_drift" => false,
        )
        o = DiffFusion.deserialise(d, ref_dict)
        @test s == d
        @test string(o) == string(m)



    end

    @testset "SimpleModel (de-)serialisation." begin
        models = setup_models(ch_one)
        ref_dict = Dict(
            "EUR-USD" => models[2],
            "One" => ch_one,
            "Full" => ch_full
        )
        #
        c = DiffFusion.simple_model("Std", models)
        s = DiffFusion.serialise(c)
        d = OrderedDict{String, Any}(
            "typename" => "DiffFusion.SimpleModel",
            "constructor" => "simple_model",
            "alias" => "Std",
            "models" => OrderedDict{String, Any}[
                OrderedDict(
                    "typename" => "DiffFusion.GaussianHjmModel",
                    "constructor" => "gaussian_hjm_model",
                    "alias" => "USD",
                    "delta" => OrderedDict{String, Any}(
                        "typename" => "DiffFusion.BackwardFlatParameter",
                        "constructor" => "BackwardFlatParameter",
                        "alias" => "",
                        "times" => [0.0],
                        "values" => [[1.0], [7.0], [15.0]],
                        ),
                    "chi" => OrderedDict{String, Any}(
                        "typename" => "DiffFusion.BackwardFlatParameter",
                        "constructor" => "BackwardFlatParameter",
                        "alias" => "",
                        "times" => [0.0],
                        "values" => [[0.01], [0.1], [0.3]],
                        ),
                    "sigma_f" => OrderedDict{String, Any}(
                        "typename" => "DiffFusion.BackwardFlatVolatility",
                        "constructor" => "BackwardFlatVolatility",
                        "alias" => "USD",
                        "times" => [0.0],
                        "values" => [[0.005], [0.006], [0.007]]
                        ),
                    "correlation_holder" => "{One}",
                    "quanto_model" => "nothing",
                    "scaling_type" => OrderedDict{String, Any}(
                        "typename"    => "DiffFusion.BenchmarkTimesScaling",
                        "constructor" => "BenchmarkTimesScaling",
                        "enumeration" => 0,
                        ),
                    ),
                OrderedDict(
                    "typename" => "DiffFusion.LognormalAssetModel",
                    "constructor" => "lognormal_asset_model",
                    "alias" => "EUR-USD",
                    "sigma_x" => OrderedDict{String, Any}(
                        "typename" => "DiffFusion.BackwardFlatVolatility",
                        "constructor" => "BackwardFlatVolatility",
                        "alias" => "EUR-USD",
                        "times" => [0.0],
                        "values" => [[0.15]]
                        ),
                    "correlation_holder" => "{One}",
                    "quanto_model" => "nothing",
                    ),
                OrderedDict(
                    "typename" => "DiffFusion.GaussianHjmModel",
                    "constructor" => "gaussian_hjm_model",
                    "alias" => "EUR",
                    "delta" => OrderedDict{String, Any}(
                        "typename" => "DiffFusion.BackwardFlatParameter",
                        "constructor" => "BackwardFlatParameter",
                        "alias" => "",
                        "times" => [0.0],
                        "values" => [[1.0], [10.0]],
                        ),
                    "chi" => OrderedDict{String, Any}(
                        "typename" => "DiffFusion.BackwardFlatParameter",
                        "constructor" => "BackwardFlatParameter",
                        "alias" => "",
                        "times" => [0.0],
                        "values" => [[0.01], [0.15]],
                        ),
                    "sigma_f" => OrderedDict{String, Any}(
                        "typename" => "DiffFusion.BackwardFlatVolatility",
                        "constructor" => "BackwardFlatVolatility",
                        "alias" => "EUR",
                        "times" => [0.0],
                        "values" => [[0.008], [0.009000000000000001]],
                        ),
                    "correlation_holder" => "{One}",
                    "quanto_model" => "{EUR-USD}",
                    "scaling_type" => OrderedDict{String, Any}(
                        "typename"    => "DiffFusion.BenchmarkTimesScaling",
                        "constructor" => "BenchmarkTimesScaling",
                        "enumeration" => 0,
                        ),
                    ),
                OrderedDict(
                    "typename" => "DiffFusion.LognormalAssetModel",
                    "constructor" => "lognormal_asset_model",
                    "alias" => "SXE50",
                    "sigma_x" => OrderedDict{String, Any}(
                        "typename" => "DiffFusion.BackwardFlatVolatility",
                        "constructor" => "BackwardFlatVolatility",
                        "alias" => "SXE50",
                        "times" => [0.0],
                        "values" => [[0.1]]
                        ),
                    "correlation_holder" => "{One}",
                    "quanto_model" => "{EUR-USD}",
                    ),
                ]
        )
        o = DiffFusion.deserialise(d, ref_dict)
        if VERSION >= v"1.7" # equality tests fail with Julia 1.6
            @test s == d
            @test string(o) == string(c)
        end
        #
        # Check that deserialisation fails
        @test_throws ArgumentError DiffFusion.deserialise(d)
        @test_throws ArgumentError DiffFusion.deserialise(d, Dict())
        #println(d)
    end

    @testset "Model SimpleModel (de-)serialisation as list." begin
        models = setup_models(ch_one)
        c = DiffFusion.simple_model("Std", models)
        s = DiffFusion.serialise_as_list(c)
        obj_dict = DiffFusion.deserialise_from_list(s)
        #
        ref_alias_list = [ "One", "EUR-USD", "USD", "EUR", "SXE50", "Std" ]
        ref_type_list = [
            DiffFusion.CorrelationHolder,
            DiffFusion.LognormalAssetModel,
            DiffFusion.GaussianHjmModel,
            DiffFusion.GaussianHjmModel,
            DiffFusion.LognormalAssetModel,
            DiffFusion.SimpleModel,
        ]
        @test [ k for k in keys(obj_dict) ] == ref_alias_list
        for (obj, obj_type) in zip(values(obj_dict), ref_type_list)
            @test isa(obj, obj_type)
        end
        # @test string(obj_dict["Std"]) == string(c) # CorrelationHolder types do not match.
        yaml_string = YAML.write(s)
        yaml_dict_list = YAML.load(yaml_string; dicttype=OrderedDict{String,Any})
        obj_dict = DiffFusion.deserialise_from_list(yaml_dict_list)
        @test [ k for k in keys(obj_dict) ] == ref_alias_list
        for (obj, obj_type) in zip(values(obj_dict), ref_type_list)
            @test isa(obj, obj_type)
        end
        @test yaml_dict_list == s
        # println(yaml_dict_list)
    end


    @testset "De-serialisation of dictionaries in list." begin
        dict_list = [
            OrderedDict(
                "alias" => "config",
                "seed" => 42
                ),
        ]
        obj_dict = DiffFusion.deserialise_from_list(dict_list)
        @test haskey(obj_dict, "config")
        @test obj_dict["config"] == Dict{String, Any}("seed" => 42, "alias" => "config")
    end


    @testset "De-serialisation of objects with derived alias." begin
        # QuasiGaussianMultiFactorModel has no alias property; its alias is
        # derived via the alias(obj) interface function from the underlying
        # Gaussian model.
        ch = DiffFusion.correlation_holder("Std")
        delta = DiffFusion.flat_parameter([ 1.0, ])
        chi = DiffFusion.flat_parameter([ 0.01, ])
        sigma_f = DiffFusion.flat_volatility("EUR", 0.005)
        gaussian_model = DiffFusion.gaussian_hjm_model("EUR", delta, chi, sigma_f, ch, nothing)
        slope_d = DiffFusion.flat_parameter("Std", -0.1)
        slope_u = DiffFusion.flat_parameter("Std", 0.1)
        qg_model = DiffFusion.quasi_gaussian_multi_factor_model(
            gaussian_model, slope_d, slope_u, 1.0e-4, 5.0e-2, nothing, nothing,
        )
        @test !hasproperty(qg_model, :alias)
        @test DiffFusion.alias(qg_model) == "EUR"
        #
        dict_list = [ DiffFusion.serialise(ch), DiffFusion.serialise(qg_model) ]
        obj_dict = DiffFusion.deserialise_from_list(dict_list)
        @test haskey(obj_dict, "Std")
        @test haskey(obj_dict, "EUR")
        @test obj_dict["EUR"] isa DiffFusion.QuasiGaussianMultiFactorModel
    end



    @testset "Context serialisation." begin
        context = DiffFusion.simple_context("Std", [ "USD", "EUR", "GBP" ] )
        s = DiffFusion.serialise(context)
        d = OrderedDict{String, Any}(
            "typename" => "DiffFusion.Context",
            "constructor" => "Context",
            "alias" => "Std",
            "numeraire" => OrderedDict{String, Any}(
                "typename" => "DiffFusion.NumeraireEntry",
                "constructor" => "NumeraireEntry",
                "context_key" => "USD",
                "model_alias" => "USD",
                "termstructure_dict" => OrderedDict{String, Any}(_empty_key => "USD")
                ),
            "rates" => OrderedDict{String, Any}(
                "EUR" => OrderedDict{String, Any}(
                    "typename" => "DiffFusion.RatesEntry",
                    "constructor" => "RatesEntry",
                    "context_key" => "EUR",
                    "model_alias" => "EUR",
                    "termstructure_dict" => OrderedDict{String, Any}(_empty_key => "EUR")
                    ),
                "GBP" => OrderedDict{String, Any}(
                    "typename" => "DiffFusion.RatesEntry",
                    "constructor" => "RatesEntry",
                    "context_key" => "GBP",
                    "model_alias" => "GBP",
                    "termstructure_dict" => OrderedDict{String, Any}(_empty_key => "GBP")
                    ), 
                "USD" => OrderedDict{String, Any}(
                    "typename" => "DiffFusion.RatesEntry",
                    "constructor" => "RatesEntry",
                    "context_key" => "USD",
                    "model_alias" => "USD",
                    "termstructure_dict" => OrderedDict{String, Any}(_empty_key => "USD")
                    )
                ),
            "assets" => OrderedDict{String, Any}(
                "EUR-USD" => OrderedDict{String, Any}(
                    "typename" => "DiffFusion.AssetEntry",
                    "constructor" => "AssetEntry",
                    "context_key" => "EUR-USD",
                    "asset_model_alias" => "EUR-USD",
                    "domestic_model_alias" => "USD", 
                    "foreign_model_alias" => "EUR",
                    "asset_spot_alias" => "EUR-USD",
                    "domestic_termstructure_dict" => OrderedDict{String, Any}(_empty_key => "USD"),
                    "foreign_termstructure_dict" => OrderedDict{String, Any}(_empty_key => "EUR")
                    ),
                "GBP-USD" => OrderedDict{String, Any}(
                    "typename" => "DiffFusion.AssetEntry",
                    "constructor" => "AssetEntry",
                    "context_key" => "GBP-USD",
                    "asset_model_alias" => "GBP-USD",
                    "domestic_model_alias" => "USD",
                    "foreign_model_alias" => "GBP",
                    "asset_spot_alias" => "GBP-USD",
                    "domestic_termstructure_dict" => OrderedDict{String, Any}(_empty_key => "USD"),
                    "foreign_termstructure_dict" => OrderedDict{String, Any}(_empty_key => "GBP")
                    )
                ),
            "forward_indices" => OrderedDict{String, Any}(),
            "future_indices" => OrderedDict{String, Any}(),
            "processes" => OrderedDict{String, Any}(),
            "fixings" => OrderedDict{String, Any}(),
        )
        o = DiffFusion.deserialise(d)
        @test s == d
        @test string(o) == string(context)
        # println(d)
    end

    @testset "ModelCalibrationResult (de-)serialisation." begin
        models = setup_models(ch_full)
        result = DiffFusion.model_calibration_result(
            models[1],
            zeros(5),
            Dict{Any, Any}()
        )
        obj_dict = Dict(
            "One" => ch_one,
            "Full" => ch_full,
        )
        d = DiffFusion.serialise(result)
        o = DiffFusion.deserialise(d, obj_dict)
        @test string(o) == string(result)
    end

end