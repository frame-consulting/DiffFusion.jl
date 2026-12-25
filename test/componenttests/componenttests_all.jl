using DiffFusion
using Test

@info "Start componenttests_all.jl."

@testset verbose=true "componenttests_all.jl" begin

    include("componenttests_fast.jl")

    # AD calculations hang on earlier versions.
    # needs seperate further investigation.
    if VERSION >= v"1.13"
        include("componenttests_slow.jl")
    end

end

@info "Finished componenttests_all.jl."
