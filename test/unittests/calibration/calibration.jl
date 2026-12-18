using DiffFusion
using Test

@testset "Test Calibration." begin

    include("implied_swaption_volatility.jl")
    include("quasi_gaussian_multi_factor_model_calibration.jl")

end
