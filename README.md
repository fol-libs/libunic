# libunic

Pure-FOL Unicode foundation (UTF-8/16/32 codecs, UAX #11 display width, UAX #29 grapheme clusters, UAX #24 scripts, UAX #9 BiDi, UAX #14 line breaking, UAX #15 normalization, and case folding) with companion CLI. Zero external dependencies beyond FOL's bundled `std`.

## Usage

In `build.fol`:

```fol
build.add_dep({
    alias = "libunic",
    source = "git",
    target = "git+https://github.com/fol-libs/libunic.git",
    version = "tag:v0.1.0",
});
```

## Commands

Build recipes live in `.make.lua` for [oslo](https://github.com/termworks/oslo):

```sh
oslo make fmt       # format all FOL files
oslo make check     # typecheck and verify proofs
oslo make test      # run test suite
oslo make verify    # fmt-check + check + test
oslo make build     # build static library + CLI into .fol/install/
```

## License

MIT. See [LICENSE](LICENSE).
