using DiffFusion
using Test

@testset "Methods for Monte-Carlo based QG model calibration" begin

    @testset "Test model calibration" begin
        
        exercise_times = [ 2.0, 5.0, 10.0]
        swap_times     = [ 5.0, 5.0, 5.0]
        rel_strikes    = [ -0.01, 0.0, 0.01 ]
        smile_matrix   = [
            0.008813092 0.008751631 0.009316437;
            0.008289485 0.008516292 0.009052135;
            0.007644434 0.007860927 0.008238922
        ]
        smile_weights = ones(size(smile_matrix))
        #
        yts = DiffFusion.flat_forward("", 0.04)

        ch = DiffFusion.correlation_holder("Std")
        DiffFusion.set_correlation!(ch, "EUR_f_1", "EUR_f_2", 0.8)
        DiffFusion.set_correlation!(ch, "EUR_f_2", "EUR_f_3", 0.8)
        DiffFusion.set_correlation!(ch, "EUR_f_1", "EUR_f_3", 0.5)
        #
        delta = DiffFusion.flat_parameter([ 1., 7., 15. ])
        chi = DiffFusion.flat_parameter([ 0.01, 0.10, 0.30 ])
        quanto_model = nothing

        # volatility parameters
        model_times = [2.0, 5.0, 10.0]
        d = size(delta.values, 1)
        n = length(model_times)

        sigma_f = DiffFusion.backward_flat_volatility(
            "Std",
            model_times,
            100.0e-4 .* ones(d, n),
        )

        slope_d = DiffFusion.backward_flat_parameter(
            "Std",
            model_times,
            0.0e-2 .* ones(d, n),
        )

        slope_u = DiffFusion.backward_flat_parameter(
            "Std",
            model_times,
            0.0e-2 .* ones(d, n),
        )

        sigma_min = 1.0e-4
        sigma_max = 500. * 1.0e-4
        slope_min = -1.0e-1
        slope_max = 1.0e-1

        ou_model = DiffFusion.ornstein_uhlenbeck_model(
            "OU",
            DiffFusion.flat_parameter("Std", 0.10),  # chi
            DiffFusion.flat_volatility("Std", 0.50),  # sigma_x
            true,  # exponential_drift
        )

        # an initial reference model
        model = DiffFusion.quasi_gaussian_multi_factor_model(
            "Std",
            delta,
            chi,
            sigma_f,
            slope_d,
            slope_u,
            sigma_min,
            sigma_max,
            ch,
            nothing,                       # quanto_model
            DiffFusion.ForwardRateScaling, # scaling_type
            ou_model,                      # volatility_model
            exp,                           # volatility_function
        )

        end_time = 10.0
        step_size = 1.0
        n_paths = 2^10

        atm_weight = 0.5
        sigma_ref = 1.0e-2
        slope_ref = 2.0e-2

        alpha_sigma = 0.05
        alpha_slope = 0.01


        # abbreviations
        implied_volatilities = (x0) -> DiffFusion._implied_volatilities(
            x0,
            exercise_times,
            swap_times,
            rel_strikes,
            yts,
            model,
            end_time,
            step_size,
            n_paths,
            DiffFusion.pseudo_brownian_increments,
        )
        qg_calibration_objective = (x0) -> DiffFusion._qg_calibration_objective(
            x0,
            exercise_times,
            swap_times,
            rel_strikes,
            smile_matrix,
            smile_weights,
            yts,
            model,
            end_time,
            step_size,
            n_paths,
            DiffFusion.pseudo_brownian_increments,
            atm_weight,
            sigma_ref,
            slope_ref,
            alpha_sigma,
            alpha_slope,
        )

        x0 = DiffFusion.model_parameters(model, false, false)
        p0 = DiffFusion.model_parameters(x0, model)
        m0 = DiffFusion.quasi_gaussian_multi_factor_model(x0, model)
        b0 = DiffFusion._qg_calibration_boundaries(3*3, sigma_min, sigma_max, slope_min, slope_max, false, false)
        v0 = implied_volatilities(x0)
        q0 = qg_calibration_objective(x0)
        @test length(x0) == 3 * length(model_times)
        @test length(b0.lower) == length(x0)
        @test length(b0.upper) == length(x0)

        x0 = DiffFusion.model_parameters(model, true, false)
        p0 = DiffFusion.model_parameters(x0, model)
        m0 = DiffFusion.quasi_gaussian_multi_factor_model(x0, model)
        b0 = DiffFusion._qg_calibration_boundaries(3*3, sigma_min, sigma_max, slope_min, slope_max, true, false)
        v0 = implied_volatilities(x0)
        q0 = qg_calibration_objective(x0)
        @test length(x0) == 6 * length(model_times)
        @test length(b0.lower) == length(x0)
        @test length(b0.upper) == length(x0)

        x0 = DiffFusion.model_parameters(model, true, true)
        p0 = DiffFusion.model_parameters(x0, model)
        m0 = DiffFusion.quasi_gaussian_multi_factor_model(x0, model)
        b0 = DiffFusion._qg_calibration_boundaries(3*3, sigma_min, sigma_max, slope_min, slope_max, true, true)
        q0 = qg_calibration_objective(x0)
        v0 = implied_volatilities(x0)
        @test length(x0) == 9 * length(model_times)
        @test length(b0.lower) == length(x0)
        @test length(b0.upper) == length(x0)

        # Jacobian calculation seems to fail for Julia 1.11 and 1.12, so we skip this test for now
        run_calibration_test = !(VERSION.minor in (11, 12))
        if run_calibration_test
            calib = DiffFusion.quasi_gaussian_multi_factor_model(
                exercise_times,
                swap_times,
                rel_strikes,  # in decimals
                smile_matrix,
                smile_weights,
                yts,
                model,
                end_time,
                step_size,
                n_paths,
                brownian_increments = DiffFusion.pseudo_brownian_increments,
                #
                with_skew = true,
                with_smile = false,
                #
                sigma_min = 1.0e-4,
                sigma_max = 5.0e-2,
                slope_min = -1.0e-1,
                slope_max = 1.0e-1,
                #
                atm_weight = 0.5,
                sigma_ref = 1.0e-2,
                slope_ref = 2.0e-2,
                #
                alpha_sigma = 0.05,
                alpha_slope = 0.01,
                #
                max_iter = 3,
            )
            #
            @test calib.model isa DiffFusion.QuasiGaussianMultiFactorModel
            Δ = calib.fit * 1e+4  # in bp
            @test maximum(abs.(Δ)) < 3.2  # tolerance in bp
            #
            # we test (de-)serialisation here, because this is where we have the full calibration result available
            d = DiffFusion.serialise(calib)
            obj_dict = Dict(
                DiffFusion.alias(ch) => ch,
                DiffFusion.alias(ou_model) => ou_model,
                "exp" => exp,
            )
            o = DiffFusion.deserialise(d, obj_dict)
            @test o isa DiffFusion.ModelCalibrationResult
        else
            @info("Skipping calibration test for Julia $(VERSION).")
        end

    end

end