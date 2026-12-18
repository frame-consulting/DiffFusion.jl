

"""
    simple_swap_cash_flows(
        exercise_time::ModelTime,
        swap_time::ModelTime,
    )

Generate fixed leg cash flow times and annuity weights.

We apply the following simplifying assumptions:
  - annual cash flows,
  - unit day count convention,
  - no settlement offset.

Change or replace this function to incorporate actual market conventions.
"""
function simple_swap_cash_flows(
    exercise_time::ModelTime,
    swap_time::ModelTime,
    )
    #
    fixed_times = collect(exercise_time:1.0:exercise_time+swap_time)
    fixed_weights = ones(length(fixed_times)-1)
    return (fixed_times = fixed_times, fixed_weights)
end


"""
    model_parameters(
        model::QuasiGaussianMultiFactorModel,
        with_skew::Bool,
        with_smile::Bool,
    )

Extract volatility and skew parameter vectors from QuasiGaussianMultiFactorModel.

Arguments with_skew and with_smile control whether skew and smile
are updated/modified during subsequent calibration.
"""
function model_parameters(
    model::QuasiGaussianMultiFactorModel,
    with_skew::Bool,
    with_smile::Bool,
    )
    #
    @assert !with_smile || with_skew   #  with_smile => with_skew
    #
    sigma_f = model.gaussian_model.sigma_T.sigma_f.values
    slope_d = model.slope_d.values
    slope_u = model.slope_u.values
    if with_smile
        return vcat(vec(sigma_f), vec(slope_d), vec(slope_u))
    elseif with_skew
        return vcat(vec(sigma_f), vec(slope_u))
    else
        return vec(sigma_f)
    end
end 


"""
    model_parameters(
        x0::AbstractVector,
        model::QuasiGaussianMultiFactorModel
    )

Convert model parameter vector to matrices.

This method relies on the result structure of method
`model_parameters(model, with_skew, with_smile)`.
"""
function model_parameters(
    x0::AbstractVector,
    model::QuasiGaussianMultiFactorModel
    )
    sigma_f_0 = model.gaussian_model.sigma_T.sigma_f  # abbreviation
    (d, n) = size(sigma_f_0.values)
    if length(x0) == (d * n)   # sigma_f only
        return (
            reshape(x0, (d, n)),
            model.slope_d.values,
            model.slope_u.values,
        )
    elseif length(x0) == (d * n * 2)
        sigma_f_values = x0[begin+0*(d * n):begin+1*(d * n)-1]
        slope_u_values = x0[begin+1*(d * n):begin+2*(d * n)-1]
        slope_d_values = -1.0 .* slope_u_values   # no smile
        return (
            reshape(sigma_f_values, (d, n)),
            reshape(slope_d_values, (d, n)),
            reshape(slope_u_values, (d, n)),
        )
    end
    @assert length(x0) == (d * n * 3)  # full parameter set
    sigma_f_values = x0[begin+0*(d * n):begin+1*(d * n)-1]
    slope_d_values = x0[begin+1*(d * n):begin+2*(d * n)-1]
    slope_u_values = x0[begin+2*(d * n):begin+3*(d * n)-1]
    return (
        reshape(sigma_f_values, (d, n)),
        reshape(slope_d_values, (d, n)),
        reshape(slope_u_values, (d, n)),
    )
end


"""
    quasi_gaussian_multi_factor_model(
        x0::AbstractVector,
        model::QuasiGaussianMultiFactorModel,
    )

Create a QuasiGaussianMultiFactorModel from a parameter vector and a
reference model.
"""
function quasi_gaussian_multi_factor_model(
    x0::AbstractVector,
    model::QuasiGaussianMultiFactorModel,
    )
    #
    sigma_f_matrix, slope_d_matrix, slope_u_matrix = model_parameters(x0, model)
    sigma_f_0 = model.gaussian_model.sigma_T.sigma_f  # abbreviation
    #
    times = sigma_f_0.times
    sigma_f = backward_flat_volatility(
        sigma_f_0.alias,
        times,
        sigma_f_matrix,
    )
    slope_d = backward_flat_parameter(
        sigma_f_0.alias,
        times,
        slope_d_matrix,
    )
    slope_u = backward_flat_parameter(
        sigma_f_0.alias,
        times,
        slope_u_matrix,
    )
    #
    gaussian_model = gaussian_hjm_model(
        model.gaussian_model.alias,
        model.gaussian_model.delta,
        model.gaussian_model.chi,
        sigma_f,  # replace vols
        model.gaussian_model.correlation_holder,
        model.gaussian_model.quanto_model,
        model.gaussian_model.scaling_type,
    )
    qg_model = quasi_gaussian_multi_factor_model(
        gaussian_model,
        slope_d,  # replace skew
        slope_u,
        model.sigma_min,
        model.sigma_max,
        model.volatility_model,
        model.volatility_function,
    )
    #
    return qg_model
end


"""
    _implied_volatilities(
        x0::AbstractVector,
        #
        exercise_times::AbstractVector,
        swap_times::AbstractVector,
        rel_strikes::AbstractVector,
        #
        yts::YieldTermstructure,
        model::QuasiGaussianMultiFactorModel,
        #
        end_time::ModelTime,
        step_size::ModelTime,
        n_paths::Int,
        brownian_increments = pseudo_brownian_increments,
    )

Calculate implied swaption volatilities for an input vector `x0`
and reference arguments which are unchanged during calibration.
"""
function _implied_volatilities(
    x0::AbstractVector,
    #
    exercise_times::AbstractVector,
    swap_times::AbstractVector,
    rel_strikes::AbstractVector,
    #
    yts::YieldTermstructure,
    model::QuasiGaussianMultiFactorModel,
    #
    end_time::ModelTime,
    step_size::ModelTime,
    n_paths::Int,
    brownian_increments = pseudo_brownian_increments,
    )
    #
    model_1 = quasi_gaussian_multi_factor_model(x0, model)
    sim_times = simulation_times(end_time, step_size)
    sim = quasi_gaussian_simulation(
        model_1,
        model_1.gaussian_model.correlation_holder,
        sim_times,
        n_paths,
        with_progress_bar = false,
        brownian_increments = brownian_increments,
    )
    smiles = [
        implied_swaption_volatilities(
            sim,
            yts,
            exercise_time,
            simple_swap_cash_flows(exercise_time, swap_time)...,
            rel_strikes,
        ).volatilities
        for (exercise_time, swap_time) in zip(exercise_times, swap_times)
    ]
    return permutedims(hcat(smiles...))   # (length(zip(exercise_times, swap_times)) , length(rel_strikes))
end


"""
    _qg_calibration_objective(
        x0::AbstractVector,
        #
        exercise_times::AbstractVector,
        swap_times::AbstractVector,
        rel_strikes::AbstractVector,  # in decimals
        smile_matrix::AbstractMatrix,
        smile_weights::Union{Number, AbstractVector, AbstractMatrix},
        #
        yts::YieldTermstructure,
        model::QuasiGaussianMultiFactorModel,
        #
        end_time::ModelTime,
        step_size::ModelTime,
        n_paths::Int,
        brownian_increments,
        #
        atm_weight,
        sigma_ref,
        slope_ref,
        #
        alpha_sigma,
        alpha_slope,
    )

The objective function for non-linear least squares calibration.

This function is used as input to `LsqFit.curve_fit(...)`.
"""
function _qg_calibration_objective(
    x0::AbstractVector,
    #
    exercise_times::AbstractVector,
    swap_times::AbstractVector,
    rel_strikes::AbstractVector,  # in decimals
    smile_matrix::AbstractMatrix,
    smile_weights::Union{Number, AbstractVector, AbstractMatrix},
    #
    yts::YieldTermstructure,
    model::QuasiGaussianMultiFactorModel,
    #
    end_time::ModelTime,
    step_size::ModelTime,
    n_paths::Int,
    brownian_increments,
    #
    atm_weight,
    sigma_ref,
    slope_ref,
    #
    alpha_sigma,
    alpha_slope,
    )
    #
    model_smile_matrix = _implied_volatilities(
        x0,
        exercise_times,
        swap_times,
        rel_strikes,
        yts,
        model,
        end_time,
        step_size,
        n_paths,
        brownian_increments,
    )
    vol_delta = (model_smile_matrix ./ smile_matrix .- 1.0) .* smile_weights
    a = -log(0.5) / 1e-4  # weight 0.5 at 100bp strike if atm_weight = 1
    atm_weights = exp.((-atm_weight * a) .* rel_strikes.^2)
    vol_delta .*= permutedims(atm_weights)
    #
    sigma_f_matrix, slope_d_matrix, slope_u_matrix = model_parameters(x0, model)
    sigma_f_delta = (sigma_f_matrix[begin+1:end,:] .-  sigma_f_matrix[begin:end-1,:]) ./ sigma_ref
    slope_d_delta = (slope_d_matrix[begin+1:end,:] .-  slope_d_matrix[begin:end-1,:]) ./ slope_ref
    slope_u_delta = (slope_u_matrix[begin+1:end,:] .-  slope_u_matrix[begin:end-1,:]) ./ slope_ref
    #
    n_y = length(vol_delta) + length(sigma_f_delta) + 2 * length(slope_d_delta)
    y0 = vcat(
        vec(vol_delta)     .* ((1.0 - alpha_sigma)*(1.0 - alpha_slope) / length(vol_delta)*n_y),
        vec(sigma_f_delta) .* (alpha_sigma / length(sigma_f_delta)*n_y),
        vec(slope_d_delta) .* (alpha_slope / length(slope_d_delta)*n_y),
        vec(slope_u_delta) .* (alpha_slope / length(slope_u_delta)*n_y),
    )
    return y0
end


"""
    _qg_calibration_boundaries(
        n_times_d,
        sigma_min,
        sigma_max,
        slope_min,
        slope_max,
        with_skew,
        with_smile,
    )

Calculate box constraints for calibration parameters.
"""
function _qg_calibration_boundaries(
    n_times_d,
    sigma_min,
    sigma_max,
    slope_min,
    slope_max,
    with_skew,
    with_smile,
    )
    @assert !with_smile || with_skew   #  with_smile => with_skew
    if with_smile
        lower = vcat(
            sigma_min .* ones(n_times_d),
            slope_min .* ones(n_times_d),
            slope_min .* ones(n_times_d),
        )
        upper = vcat(
            sigma_max .* ones(n_times_d),
            slope_max .* ones(n_times_d),
            slope_max .* ones(n_times_d),
        )
        return (lower = lower, upper = upper)
    elseif with_skew
        lower = vcat(
            sigma_min .* ones(n_times_d),
            slope_min .* ones(n_times_d),
        )
        upper = vcat(
            sigma_max .* ones(n_times_d),
            slope_max .* ones(n_times_d),
        )
        return (lower = lower, upper = upper)
    end
    return (
        lower = sigma_min .* ones(n_times_d),
        upper = sigma_max .* ones(n_times_d)
    )
end


"""
    quasi_gaussian_multi_factor_model(
        exercise_times::AbstractVector,
        swap_times::AbstractVector,
        rel_strikes::AbstractVector,
        smile_matrix::AbstractMatrix,
        smile_weights::Union{Nothing, AbstractVector, AbstractMatrix},
        #
        yts::YieldTermstructure,
        model::QuasiGaussianMultiFactorModel,
        #
        end_time::ModelTime,
        step_size::ModelTime,
        n_paths::Int;
        brownian_increments = pseudo_brownian_increments,
        #
        with_skew = true,
        with_smile = true,
        #
        sigma_min = 1.0e-4,
        sigma_max = 5.0e-2,
        slope_min = -1.0e-1,
        slope_max = 1.0e-1,
        #
        atm_weight = 0.0,
        sigma_ref = 1.0e-2,
        slope_ref = 2.0e-2,
        #
        alpha_sigma = 0.0,
        alpha_slope = 0.0,
        #
        max_iter = 10,
        show_trace = true,
    )

Calibrate a QuasiGaussianMultiFactorModel via Monte-Carlo simulation.

`exercise_times` and `swap_times` specify swaption times in years. Lists must be of
equal length. Swaptions are generated from tuples of elements from both lists.

`rel_strikes` specify swaption strikes in decimals as offset to forward swap rate.
Forward swap rate is calculated from the simulation.

`smile_matrix` specifies the input normal volatilities for each exercise/swap and
relative strike.

`smile_weights` represent weights used for calibration and assigned to model
versus input volatilities. If argument is a vector then weights are equally assigned
to all relative strikes per exercise/swap. Otherwise, size must match the size of
`smile_matrix`.

`yts` is a yield curve used to calculate forward swap rates without tenor basis.

`model` is a reference model used to derive initial values and configuration.

`end_time` and `step_size` specify the time grid for simulation. See function
`simulation_times`.

`n_paths` specifies the number of Monte-Carlo paths for simulation.

`brownian_increments` specifies a function to calculate Brownian motion
increments for Monte-Carlo simulation.

`with_skew` and `with_smile` specify whether only `sigma_f` is used for
calibration (`false`/`false`), if `slope_d` is constraint to `-slope_u`
calibration  (`true`/`false`) or if all volatility parameters are calibrated
independently (`true`/`true`).

`sigma_min` and `sigma_max` specify box constraints for `sigma_f`.

`slope_min` and `slope_max` specify box constraints for `slope_d` and
`slope_u`.

`atm_weight` allows putting additional calibration weight to at-the-money
strikes.

`sigma_ref` and `slope_ref` specify reference values when calculating
differences in `sigma_f`, `slope_d` and `slope_u` for parameter regularisation.

`alpha_sigma` and `alpha_slope` specify regularisation parameters to penalise
differing parameter values across risk factors. This aims at avoiding
degenerated model parametrisations during calibration.

`max_iter` specifies the maximum number of iterations during optimisation via
`LsqFit.curve_fit(...)`.

`show_trace` specifies whether to output optimisation details during
calibration.
"""
function quasi_gaussian_multi_factor_model(
    exercise_times::AbstractVector,
    swap_times::AbstractVector,
    rel_strikes::AbstractVector,  # in decimals
    smile_matrix::AbstractMatrix,
    smile_weights::Union{Nothing, AbstractVector, AbstractMatrix},
    #
    yts::YieldTermstructure,
    model::QuasiGaussianMultiFactorModel,
    #
    end_time::ModelTime,
    step_size::ModelTime,
    n_paths::Int;
    brownian_increments = pseudo_brownian_increments,
    #
    with_skew = true,
    with_smile = true,
    #
    sigma_min = 1.0e-4,
    sigma_max = 5.0e-2,
    slope_min = -1.0e-1,
    slope_max = 1.0e-1,
    #
    atm_weight = 0.0,
    sigma_ref = 1.0e-2,
    slope_ref = 2.0e-2,
    #
    alpha_sigma = 0.0,
    alpha_slope = 0.0,
    #
    max_iter = 10,
    show_trace = true,
    )
    #
    @assert length(exercise_times) > 0
    @assert length(swap_times) == length(exercise_times)
    @assert length(rel_strikes) > 0
    @assert size(smile_matrix) == (length(exercise_times), length(rel_strikes))
    if !isnothing(smile_weights)
        @assert size(smile_weights, 1) == length(exercise_times)
        if length(size(smile_weights)) > 1
            @assert size(smile_weights, 2) == length(rel_strikes)
        end
    else
        smile_weights = 1.0
    end
    #
    @assert !with_smile || with_skew   #  with_smile => with_skew
    #
    F(x) = _qg_calibration_objective(
        x,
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
        brownian_increments,
        atm_weight,
        sigma_ref,
        slope_ref,
        alpha_sigma,
        alpha_slope,
    )
    x0 = model_parameters(model, with_skew, with_smile)
    y0 = F(x0)
    #
    (lower, upper) = _qg_calibration_boundaries(
        length(model.gaussian_model.sigma_T.sigma_f.values),
        sigma_min,
        sigma_max,
        slope_min,
        slope_max,
        with_skew,
        with_smile,
    )
    #
    @info("Calibrate QuasiGaussianMultiFactorModel...")
    lsqfit_results = LsqFit.curve_fit(
        (p, x) -> F(x),
        zeros(length(y0)),
        zeros(length(y0)),
        x0,
        maxIter  = max_iter,
        autodiff = :forwarddiff,
        lower = lower,
        upper = upper,
        show_trace = show_trace,
    )
    @info("Finished calibration, calculate results...")
    x1 = lsqfit_results.param
    model_smile_matrix = _implied_volatilities(
        x1,
        exercise_times,
        swap_times,
        rel_strikes,
        yts,
        model,
        end_time,
        step_size,
        n_paths,
        brownian_increments,
    )
    model_1 = quasi_gaussian_multi_factor_model(x1, model)
    @info("Done calibration.")
    return (
        model = model_1,
        model_smile_matrix = model_smile_matrix,
        lsqfit_results = lsqfit_results
    )
end


"""
Modify trace output globally for `LsqFit.curve_fit(...)`.
"""
function __init__()
    @eval function Base.show(io::IO, t::LsqFit.LMState)
        @printf io "  LsqFit.LMState: iter = %2d  |f| = %14e  |∇| = %14e" t.iteration t.value t.g_norm
    end
end