using DiffFusion
using Test

@testset "ModelCalibrationResult." begin

    model = DiffFusion.lognormal_asset_model(
        "EUR-USD",
        DiffFusion.flat_volatility("EUR-USD", 0.15),
        DiffFusion.correlation_holder("Std"),
        nothing,
    )
    fit = zeros(5)
    additional_info = Dict("test" => 1.0)

    result = DiffFusion.model_calibration_result(model, fit, additional_info)
    @test DiffFusion.calibrated_model(result) == model
    @test DiffFusion.calibration_fit(result) == fit
    @test DiffFusion.calibration_additional_info(result) == additional_info
    
end
