# Benchmark results

```sh
cl-repo sbcl --non-interactive --eval '(require :asdf)' \
  --eval '(asdf:load-system "value-protocol/bench")' --eval '(value-protocol/bench:run)'
```

2026-12-09, darwin/arm64:

```
SBCL 2.6.11, 2,000,000 records of three doubles, flat: T
                              records     flat
fill                            23 ms     3 ms
sum all fields, 20 passes       35 ms    33 ms
update one field of each        24 ms     1 ms
full GC with the data live      44 ms     8 ms
```

- Fill uses `p3-vset`, the sum and the update use `do-value-vector`.
- Reads are level on SBCL, which already keeps double slots unboxed.
- The gains are in fills, updates and the GC.
- 0.1.0 filled with `(setf (p3-vref v i) (p3 …))`, which builds each record first: 47 ms.
