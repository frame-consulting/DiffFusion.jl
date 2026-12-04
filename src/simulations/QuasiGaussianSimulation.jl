

"""
    quasi_gaussian_simulation(
        model::QuasiGaussianModel,
        ch::CorrelationHolder,
        times::AbstractVector,
        n_paths::Int;
        with_progress_bar::Bool = true,
        brownian_increments::Function = pseudo_brownian_increments,
        store_brownian_increments::Bool = false,
        )

Calculate a Monte-Carlo simulation for a Quasi-Gaussian model.
"""
function quasi_gaussian_simulation(
    model::QuasiGaussianModel,
    ch::CorrelationHolder,
    times::AbstractVector,
    n_paths::Int;
    with_progress_bar::Bool = true,
    brownian_increments::Function = pseudo_brownian_increments,
    store_brownian_increments::Bool = false,
    )
    if isnothing(model.volatility_model)
        return quasi_gaussian_simulation_with_local_volatility(
            model, ch, times, n_paths,
            with_progress_bar = with_progress_bar,
            brownian_increments = brownian_increments,
            store_brownian_increments = store_brownian_increments,
        )
    else
        return quasi_gaussian_simulation_with_volatility_model(
            model, ch, times, n_paths,
            with_progress_bar = with_progress_bar,
            brownian_increments = brownian_increments,
            store_brownian_increments = store_brownian_increments,
        )
    end
end



"""
    quasi_gaussian_simulation_step_with_local_volatility!(
        X::AbstractArray,
        times::AbstractVector,
        model::QuasiGaussianModel,
        idx_dict::AbstractDict,
        Gamma::AbstractMatrix,
        dZ::AbstractArray,
        idx::Integer,   # simulate time step idx -> (idx + 1)
        )

Simulate a single Monte-Carlo time step for a QuasiGaussianModel.
"""
function quasi_gaussian_simulation_step_with_local_volatility!(
    X::AbstractArray,
    times::AbstractVector,
    model::QuasiGaussianModel,
    idx_dict::AbstractDict,
    Gamma::AbstractMatrix,
    dZ::AbstractArray,
    idx::Integer,   # simulate time step idx -> (idx + 1)
    )
    #
    @assert size(X, 2) == size(dZ, 2)  # n_paths
    @assert size(X, 3) == size(dZ, 3) + 1  # n_times
    @assert size(X, 3) == length(times)
    #
    @assert idx > 0
    @assert idx < length(times)
    #
    t_0 = times[idx]
    t_1 = times[idx + 1]
    X_0 = @view(X[:,:,idx])
    X_1 = @view(X[:,:,idx + 1])
    SX = model_state(X_0, idx_dict, nothing)
    (d_Sigma, n_paths, _) = size(dZ)
    #
    X_1 .= Theta_vectorized(model, t_0, t_1, SX)
    X_1 .= X_1 .+ H_T(model, t_0, t_1)' * X_0
    #
    Cov = covariance_vectorized(model, Gamma, t_0, t_1, SX)
    ΣdW = similar(Cov, (d_Sigma,))
    for p in 1:n_paths
        Cov_p = @view Cov[:,:,p]
        L = cholesky!(Cov_p).L
        dZ_p = @view dZ[:, p, idx]
        mul!(ΣdW, L, dZ_p)
        X_1_p = @view X[1:d_Sigma, p, idx + 1]
        X_1_p .= X_1_p .+ ΣdW
    end
end




"""
    quasi_gaussian_simulation_with_local_volatility(
        model::QuasiGaussianModel,
        ch::CorrelationHolder,
        times::AbstractVector,
        n_paths::Int;
        with_progress_bar::Bool = true,
        brownian_increments::Function = pseudo_brownian_increments,
        store_brownian_increments::Bool = false,
        )

Calculate a Monte-Carlo simulation for a Quasi-Gaussian model.

This function relies on the internal structure of the `QuasiGaussianModel`.

This function assumes local volatility function and no volatility model.
"""
function quasi_gaussian_simulation_with_local_volatility(
    model::QuasiGaussianModel,
    ch::CorrelationHolder,
    times::AbstractVector,
    n_paths::Int;
    with_progress_bar::Bool = true,
    brownian_increments::Function = pseudo_brownian_increments,
    store_brownian_increments::Bool = false,
    )
    #
    @assert isnothing(model.volatility_model)
    #
    times = [ ModelTime(t) for t in times]  # we require ModelTime in Theta_vectorized(...)
    dZ = brownian_increments(
        length(state_alias_Sigma(model)),
        n_paths,
        length(times) - 1,
    )
    #
    model_value_type = eltype(model.gaussian_model.sigma_T.sigma_f.values)
    X = zeros(model_value_type, length(state_alias(model)), n_paths, length(times))
    #
    iter = 1:length(times)-1
    if with_progress_bar
        iter = ProgressBar(iter)
    end
    #
    idx_dict = alias_dictionary(state_alias(model))
    #
    Gamma = ch(factor_alias(model))
    #
    for idx in iter
        quasi_gaussian_simulation_step_with_local_volatility!(
            X,
            times,
            model,
            idx_dict,
            Gamma,
            dZ,
            idx,
        )
    end
    #
    if !store_brownian_increments
        dZ = nothing
    end
    #
    return Simulation(model, times, X, dZ)
end


"""
    quasi_gaussian_simulation_step_with_volatility_model!(
        X::AbstractArray,
        times::AbstractVector,
        model::QuasiGaussianModel,
        idx_dict::AbstractDict,
        Gamma::AbstractMatrix,
        dZ::AbstractArray,
        idx::Integer,   # simulate time step idx -> (idx + 1)
        )

Simulate a single Monte-Carlo time step for a QuasiGaussianModel with
pre-simulated stochastic volatility model.
"""
function quasi_gaussian_simulation_step_with_volatility_model!(
    X::AbstractArray,
    times::AbstractVector,
    model::QuasiGaussianModel,
    idx_dict::AbstractDict,
    Gamma::AbstractMatrix,
    dZ::AbstractArray,
    idx::Integer,   # simulate time step idx -> (idx + 1)
    )
    #
    @assert size(X, 2) == size(dZ, 2)  # n_paths
    @assert size(X, 3) == size(dZ, 3) + 1  # n_times
    @assert size(X, 3) == length(times)
    #
    @assert idx > 0
    @assert idx < length(times)
    #
    t_0 = times[idx]
    t_1 = times[idx + 1]
    SX = model_state(@view(X[:,:,idx]), idx_dict, nothing)  # X_0 w/ stoch vol
    X_0 = @view(X[begin:length(state_alias(model)), :, idx])  # w/o stoch vol
    X_1 = @view(X[begin:length(state_alias(model)), :, idx + 1])
    (d_Sigma, n_paths, _) = size(dZ)
    #
    X_1 .= Theta_vectorized(model, t_0, t_1, SX)
    X_1 .= X_1 .+ H_T(model, t_0, t_1)' * X_0
    #
    Cov = covariance_vectorized(model, Gamma, t_0, t_1, SX)
    ΣdW = similar(Cov, (d_Sigma,))
    for p in 1:n_paths
        Cov_p = @view Cov[:,:,p]
        L = cholesky!(Cov_p).L
        dZ_p = @view dZ[:, p, idx]
        mul!(ΣdW, L, dZ_p)
        X_1_p = @view X[1:d_Sigma, p, idx + 1]
        X_1_p .= X_1_p .+ ΣdW
    end
end



"""
    quasi_gaussian_simulation_with_volatility_model(
        model::QuasiGaussianModel,
        ch::CorrelationHolder,
        times::AbstractVector,
        n_paths::Int;
        with_progress_bar::Bool = true,
        brownian_increments::Function = pseudo_brownian_increments,
        store_brownian_increments::Bool = false,
        )

Calculate a Monte-Carlo simulation for a Quasi-Gaussian model.

This function relies on the internal structure of the `QuasiGaussianModel`.

We impose the following assumptions:
  - a volatility model is provided via `QuasiGaussianModel`,
  - the volatility model is a `SimpleModel`,
  - stochastic volatility is independent of rates risk factors.
"""
function quasi_gaussian_simulation_with_volatility_model(
    model::QuasiGaussianModel,
    ch::CorrelationHolder,
    times::AbstractVector,
    n_paths::Int;
    with_progress_bar::Bool = true,
    brownian_increments::Function = pseudo_brownian_increments,
    store_brownian_increments::Bool = false,
    )
    #
    @assert !isnothing(model.volatility_model)
    @assert !isnothing(model.volatility_function)
    #
    times = [ ModelTime(t) for t in times]  # we require ModelTime in Theta_vectorized(...)
    dZ = brownian_increments(
        length(state_alias_Sigma(model)) + length(state_alias_Sigma(model.volatility_model)),
        n_paths,
        length(times) - 1,
    )
    dZ_Sigma = @view dZ[ begin : length(state_alias_Sigma(model)), :, : ]
    dZ_stvol = @view dZ[ end - length(state_alias_Sigma(model.volatility_model)) + 1 : end, :, :]
    #
    model_value_type = eltype(model.gaussian_model.sigma_T.sigma_f.values)
    X = zeros(
        model_value_type,
        length(state_alias(model)) + length(state_alias(model.volatility_model)),
        n_paths,
        length(times)
    )
    #
    saved_brownian_increments = (n_states, n_paths, n_times) -> dZ_stvol
    sim_stvol = simple_simulation(
        model.volatility_model,
        ch,
        times,
        n_paths,
        with_progress_bar = with_progress_bar,
        brownian_increments = saved_brownian_increments,
    )
    X_stvol = @view X[ end - length(state_alias(model.volatility_model)) + 1 : end, :, :]
    X_stvol .= sim_stvol.X
    #
    iter = 1:length(times)-1
    if with_progress_bar
        iter = ProgressBar(iter)
    end
    #
    alias_list = vcat(
        state_alias(model),
        state_alias(model.volatility_model),
    )
    idx_dict = alias_dictionary(alias_list)
    #
    Gamma = ch(factor_alias(model))
    #
    for idx in iter
        quasi_gaussian_simulation_step_with_volatility_model!(
            X,
            times,
            model,
            idx_dict,
            Gamma,
            dZ_Sigma,
            idx,
        )
    end
    #
    if !store_brownian_increments
        dZ = nothing
    end
    #
    composite_alias = alias(model) * "_" * alias(model.volatility_model)
    composite_model = DiffFusion.diagonal_model(
        composite_alias,
        [ model, model.volatility_model ],
    )
    return Simulation(composite_model, times, X, dZ)
end
