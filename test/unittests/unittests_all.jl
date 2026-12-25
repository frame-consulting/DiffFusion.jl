
using Test

@info "Start unittests_all.jl."

@testset verbose=true "unittests_all.jl" begin

    include("unittests_fast.jl")

    # AD calculations hang on earlier versions.
    # needs seperate further investigation.
    if VERSION >= v"1.13"
        include("unittests_slow.jl")
    end

end

@info "Finished unittests_all.jl."
