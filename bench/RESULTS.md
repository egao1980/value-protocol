# Benchmark results

```sh
cl-repo sbcl --non-interactive --eval '(require :asdf)' \
  --eval '(asdf:load-system "value-protocol/bench")' --eval '(value-protocol/bench:run)'
```

2026-12-09, darwin/arm64:

```
SBCL 2.6.11, 2,000,000 records of three doubles, flat: T
                              records     flat
fill                            28 ms    47 ms
sum all fields, 20 passes       34 ms    34 ms
update one field of each        36 ms     2 ms
full GC with the data live      48 ms     8 ms
```

- Fill is slower flat: storing a whole record still builds it first.
- Reads are level on SBCL, which already keeps double slots unboxed.
- The gains are in updates and in the GC.
