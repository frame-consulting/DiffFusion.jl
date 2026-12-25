using DiffFusion
using Distributed
using OrderedCollections
using Test

# Foreign types used to verify that serialise rejects objects that are not
# defined in the DiffFusion module. ForeignEnum and ForeignStruct print
# without a module prefix, ForeignModule.NestedEnum and
# ForeignModule.NestedStruct print with one.
@enum ForeignEnum foreign_enum_value

struct ForeignStruct
    x::Int
end

module ForeignModule
    @enum NestedEnum nested_enum_value

    struct NestedStruct
        y::Int
    end
end

@testset "Serialise and de-serialise models and term structures." begin

    @testset "Basic object types serialisation" begin
        @test_throws ErrorException DiffFusion.serialise('1')
        @test DiffFusion.serialise(nothing) == "nothing"
        @test DiffFusion.serialise("Std") == "Std"
        @test DiffFusion.serialise(42) == 42
        @test DiffFusion.serialise(42.1) == 42.1
        @test DiffFusion.serialise(true) == true
        @test DiffFusion.serialise(false) == false
        #
        d = Dict("A" => 1, "B" => 2.0, "C" => "Std" )
        @test DiffFusion.serialise(d) == OrderedCollections.OrderedDict{String, Any}(
            "B" => 2.0,
            "A" => 1,
            "C" => "Std"
        )
    end

    @testset "Simple Remote call serialisation." begin
        f = remotecall(()-> "Std", workers()[1])
        @test DiffFusion.serialise(f) == "Std"
        f = remotecall(()-> 42.1, workers()[1])
        @test DiffFusion.serialise(f) == 42.1
    end

    @testset "Basic object types de-serialisation" begin
        @test isnothing(DiffFusion.deserialise("nothing"))
        @test DiffFusion.deserialise("Std") == "Std"
        @test DiffFusion.deserialise(42) == 42
        @test DiffFusion.deserialise(42.1) == 42.1
        #
        o = OrderedCollections.OrderedDict{String, Any}(
            "B" => 2.0,
            "A" => 1,
            "C" => "Std"
        )
        @test DiffFusion.deserialise(o) == Dict("A" => 1, "B" => 2.0, "C" => "Std" )
    end

    @testset "Function name serialisation" begin
        ufo(x) = "ufo" * string(x)
        @test DiffFusion.serialise(exp) == "{exp}"
        @test DiffFusion.serialise(ufo) == "{ufo}"
        #
        d = Dict("exp" => exp, "ufo" => "ufo")
        @test DiffFusion.deserialise("{exp}", d) == exp
        @test DiffFusion.deserialise("{ufo}", d) == "ufo"
    end

    @testset "Enumeration (de-)serialisation" begin
        #
        # (object, typename, constructor, enumeration value)
        examples = [
            (DiffFusion.ForwardRateScaling,         "DiffFusion.BenchmarkTimesScaling", "BenchmarkTimesScaling", 0),
            (DiffFusion.ZeroRateScaling,            "DiffFusion.BenchmarkTimesScaling", "BenchmarkTimesScaling", 1),
            (DiffFusion.DiagonalScaling,            "DiffFusion.BenchmarkTimesScaling", "BenchmarkTimesScaling", 2),
            (DiffFusion.NoPathInterpolation,       "DiffFusion.PathInterpolation",     "PathInterpolation",     0),
            (DiffFusion.LinearPathInterpolation,   "DiffFusion.PathInterpolation",     "PathInterpolation",     1),
            (DiffFusion.SwaptionCashSettlement,    "DiffFusion.SwaptionSettlement",    "SwaptionSettlement",    0),
            (DiffFusion.SwaptionPhysicalSettlement, "DiffFusion.SwaptionSettlement",   "SwaptionSettlement",    1),
        ]
        for (o, typename, constructor, value) in examples
            d = DiffFusion.serialise(o)
            @test d == OrderedCollections.OrderedDict{String, Any}(
                "typename"    => typename,
                "constructor" => constructor,
                "enumeration" => value,
            )
            @test DiffFusion.deserialise(d) == o
        end
        #
        # Enums not defined in DiffFusion are rejected with an informative
        # error, both when the type name prints with and without a module
        # prefix.
        @test_throws ArgumentError DiffFusion.serialise(foreign_enum_value)
        @test_throws ArgumentError DiffFusion.serialise(ForeignModule.nested_enum_value)
        err = try
            DiffFusion.serialise(foreign_enum_value)
            nothing
        catch e
            e
        end
        @test isa(err, ArgumentError)
        @test occursin("ForeignEnum", sprint(showerror, err))
    end

    @testset "Foreign struct serialisation" begin
        # Structs not defined in DiffFusion are rejected with an informative
        # error, both when the type name prints with and without a module
        # prefix. Previously a struct defined in Main serialised silently
        # into an unresolvable payload.
        @test_throws ArgumentError DiffFusion.serialise(ForeignStruct(1))
        @test_throws ArgumentError DiffFusion.serialise(ForeignModule.NestedStruct(1))
        err = try
            DiffFusion.serialise(ForeignStruct(1))
            nothing
        catch e
            e
        end
        @test isa(err, ArgumentError)
        @test occursin("ForeignStruct", sprint(showerror, err))
    end

end
