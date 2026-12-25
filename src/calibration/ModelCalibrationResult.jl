
"""
A struct to hold the result of a model calibration.

# Fields
- `model`: The calibrated model.
- `fit`: The fit of the model to the data.
- `additional_info`: Additional information about the calibration.
"""
struct ModelCalibrationResult{T1<:Model, T2<:AbstractArray, T3<:AbstractDict}
    model::T1
    fit::T2
    additional_info::T3
end


"""
    model_calibration_result(
        model::Model,
        fit::AbstractArray = [],
        additional_info::OrderedDict{String, Any} = OrderedDict{String, Any}()
        )

Create a new ModelCalibrationResult with the given model, fit, and additional information.
"""
function model_calibration_result(
    model::Model,
    fit::AbstractArray = [],
    additional_info::AbstractDict = OrderedDict{String, Any}()
    )
    #
    return ModelCalibrationResult(model, fit, additional_info)
end


"""
    calibrated_model(result::ModelCalibrationResult)

    Return the calibrated model from a ModelCalibrationResult.
"""
function calibrated_model(result::ModelCalibrationResult)
    return result.model
end


"""
    calibration_fit(result::ModelCalibrationResult)

    Return the fit of the model to the data from a ModelCalibrationResult.
"""
function calibration_fit(result::ModelCalibrationResult)
    return result.fit
end


"""
    calibration_additional_info(result::ModelCalibrationResult)

    Return the additional information about the calibration from a ModelCalibrationResult.
"""
function calibration_additional_info(result::ModelCalibrationResult)
    return result.additional_info
end
