# Build with: julia --project=docs docs/make.jl
# The code blocks in the pages run during the build, and an error stops it.
using Documenter, LogicSynthesis

makedocs(;
    sitename="LogicSynthesis.jl",
    modules=[LogicSynthesis],
    checkdocs=:exports,
    format=Documenter.HTML(; prettyurls=get(ENV, "CI", "false") == "true",
                           edit_link="main"),
    repo=Documenter.Remotes.GitHub("nidirene", "abc.jl"),
    pages=[
        "Home" => "index.md",
        "Tutorial" => "tutorial.md",
        "Guides" => ["circuits.md", "optimization.md", "mapping.md",
                     "verification.md", "sequential.md"],
        "Working with ABC" => "abc.md",
        "Reference" => "reference.md",
    ])
