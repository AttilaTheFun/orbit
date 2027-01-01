"""Use the Chromium driver from the exact Shaker package under test."""

def _browser_support(ctx):
    for source in ctx.attr.sources:
        ctx.symlink(ctx.path(source), source.name.split("/")[-1])
    ctx.file("BUILD.bazel", 'exports_files(glob(["*.swift"]))\n')

browser_support = repository_rule(
    implementation = _browser_support,
    attrs = {"sources": attr.label_list(allow_files = [".swift"])},
)
