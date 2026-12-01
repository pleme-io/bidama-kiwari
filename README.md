# bidama-kiwari

kiwari (木割): the proportioning rule-book — one grammar spec (rules, how each node lowers, roles) and the artifacts rendered from it: tree-sitter's grammar.js and tree-sitter.json, its highlight, fold, indent and locals queries, and the spec as JSON for Rust; blue's own grammar is `kiwari::blue()`

kiwari (木割): a blue bidama: the proportioning rule-book — one grammar spec (rules, how each node lowers, roles) and the artifacts rendered from it

## Use

In a project's Bluefile:

```
source("bidama-kiwari", "github:pleme-io/bidama-kiwari", "bidamas")
```

Then run `blue lock .` and load it from a `.b` file:

```
use("kiwari", ...)
```

## Develop

```
nix flake check
BLUE_PATH=bidamas blue test bidamas/kiwari/kiwari.b
```

`nix flake update blue` takes a new blue.

## History

Split from pleme-io/blue's `bidamas/kiwari` with its history.
