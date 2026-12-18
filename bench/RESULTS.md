# Benchmark report

2026-12-10, value-protocol 0.2.4 (the music-theory section: 0.2.5), Apple Silicon Mac (darwin/arm64).

A `simple-vector` of records against a flat value vector, 2,000,000 records, two shapes:

- `p3`: three `double-float` fields
- `rgba`: four `(unsigned-byte 8)` fields

Each time is the best of three runs. The machine also ran CI jobs during the session, so read differences under about 20% as noise.

```sh
cl-repo sbcl --non-interactive --eval '(require :asdf)' \
  --eval '(asdf:load-system "value-protocol/bench")' --eval '(value-protocol/bench:run)'
```

## Summary

Speed-up of flat over records (records time / flat time; below 1 means flat is slower):

| Operation | SBCL 2.6.11 | CCL 1.14 | ECL 26.5.5 | ABCL 1.9.2 |
|---|---|---|---|---|
| fill, p3 | 13x | 25x | 0.9x | 0.2x |
| fill, rgba | 9x | 13x | 0.6x | 0.03x |
| read every field ×10, p3 | 1.2x | 1.1x | 0.9x | 0.7x |
| read every field ×10, rgba | 1.5x | 1.2x | 1.4x | 61x |
| read, records in random order, p3 | 13x | 5x | 3.4x | 1.1x |
| read, records in random order, rgba | 14x | 4x | 4x | 148x |
| update one field, p3 | 20x | 45x | 2.9x | 0.8x |
| update one field, rgba | 28x | 53x | 5x | 1.5x |
| update then minor GC, p3 | 12x | 7x | 2.4x | 1.0x |
| update then minor GC, rgba | 14x | 5x | 4x | 1.3x |
| full GC with the data live, p3 | 6x | 8x | 14x | 1.0x |
| full GC with the data live, rgba | 5x | 6x | 5x | 1.1x |

What it shows:

- **SBCL and CCL**: fills and updates are 9 to 50 times faster and allocate nothing (92 MB a pass with records). A full GC with the data live is 5 to 8 times faster.
- **Reads** are 10 to 50% faster flat when the records sit in allocation order, which is their best case. Against the same records in random order, as in a long-lived collection, flat is 4 to 14 times faster.
- **ECL**: reads of bytes, updates and GC gain; fills do not, and doubles are level. Doubles are boxed on every read and write there.
- **ABCL**: it has no specialised array for doubles, so `p3` falls back to boxed storage (`flat-p` is NIL) and gains nothing. It has no signed integer arrays either, so a record with a signed field is boxed too. Since 0.2.6 byte vectors beat records on every row but fill (see below, [#11](https://github.com/egao1980/value-protocol/issues/11)).
- An update of a record vector builds a new record for each element. That is where the time and the minor-GC cost go.

## CCL 1.14 on Apple Silicon, 0.2.7

In [#16](https://github.com/egao1980/value-protocol/issues/16), moving the
type declaration inside `locally` slowed reads from flat double columns.
Placing `the` around `locally` on CCL restores the earlier performance.
Writes still check the field type and index.

The table shows milliseconds for ten passes over two million records.
Each column comes from a separate `bench/run.sh ccl` run on the same
machine. Other builds were running, so small differences are noise.

| Flat vector | 0.2.6 | 0.2.7 run 1 | 0.2.7 run 2 |
|---|---:|---:|---:|
| Three doubles | 1284.6 | 79.8 | 94.2 |
| Four bytes | 80.9 | 55.8 | 60.1 |

## ABCL, 0.2.5 to 0.2.6

[#11](https://github.com/egao1980/value-protocol/issues/11). 2,000,000 records, ms, flat column only (records in brackets), `bench/run.sh`, each Lisp in a fresh process after a compile run.

| | ABCL 0.2.5 | ABCL 0.2.6 | SBCL 0.2.5 / 0.2.6 | CCL 0.2.5 / 0.2.6 | ECL 0.2.5 / 0.2.6 |
|---|---|---|---|---|---|
| fill, rgba | 470 (37) | 44 (17) | 1.9 / 1.9 | 15.6 / 11.2 | 74 / 40 |
| update one field, rgba | 276 (360) | 1 (334) | 0.7 / 0.7 | 3.8 / 3.5 | 38 / 38 |
| read every field ×10, rgba | 96 (1448) | 90 (1230) | 10.4 / 10.9 | 65 / 67 | 483 / 482 |
| fill, p3 | 82 (18) | 95 (17) | 2.0 / 1.9 | 12.2 / 11.2 | 86 / 64 |
| update one field, p3 | 1288 (599) | 599 (520) | 1.0 / 1.1 | 30 / 29 | 71 / 72 |
| read every field ×10, p3 | 3536 (2321) | 2283 (2291) | 13.3 / 13.2 | 691 / 717 | 1367 / 1392 |

ABCL `p3` is boxed (no double arrays), so its flat column is a vector of records. ABCL times vary by about 30% from run to run; a run that also compiles the code is several times slower.

What changed:

- **`(the fixnum …)` on the cell index.** ABCL compiles a safe `the fixnum` to a slow type test, about 30 ns a cell (and does not signal). The index arithmetic is left undeclared on ABCL; the `aref` still checks the bounds.
- **One column read per store.** `-vset`, `-vref` and `(setf -vref)` read each column of the vector once into a variable. ABCL called the structure accessor for every field. The variables are not declared: ECL checks a declared array type at each binding, and fills there got faster too.
- **Range checks on loop writes.** A write in `do-value-vector` tested `(typep v '(unsigned-byte 8))`, which ABCL runs through its generic type test (about 80 ns). Integer ranges are now tested with two comparisons.
- **Boxed vectors in `do-value-vector`** read the column once per loop, then one `svref` per element: ABCL `p3` reads and updates are now level with records.

The CCL `p3` read row is slower than 0.2.4 (78 ms); that came with 0.2.5 and is [#16](https://github.com/egao1980/value-protocol/issues/16).

## Read speed, 0.2.3 to 0.2.4

Read every field, 10 passes, flat, in ms:

| | SBCL | CCL | ECL | ABCL |
|---|---|---|---|---|
| p3, 0.2.3 | 17.4 | 101.7 | 1778 | 3710 |
| p3, 0.2.4 | 13.5 | 78.3 | 1400 | 3699 |
| rgba, 0.2.3 | 18.0 | 104.5 | 628 | 14723 |
| rgba, 0.2.4 | 10.7 | 55.8 | 484 | 22 |

What changed in `do-value-vector`, following what NumPy, Numba, Julia and .NET do for arrays of records:

- the columns are read from the vector once, before the loop
- the range is checked once, and reads in the loop skip the bounds check (writes keep every check)
- integer fields take whole bytes (a 0..6 field used a 4-bit array), and small signed and unsigned fields share one column

## What is measured

| Row | Records | Flat |
|---|---|---|
| fill | `(setf (svref v i) (p3 …))` | `(p3-vset v i …)` |
| read every field | `svref`, then the readers | `do-value-vector` |
| the same, records in random order | the same vector, shuffled | not applicable: a flat vector has no order of allocation |
| update one field | `(incf (p3-y (svref v i)) 1d0)`, which builds a new record | `do-value-vector`, `(incf y 1d0)` |
| update then minor GC | the update, then `(gc)` | the same |
| full GC with the data live | `(gc :full t)` with only that vector alive | the same |

Allocation is reported on SBCL and CCL only.

## Raw output

```
SBCL 2.6.11, Darwin ARM64
flat p3: T, flat rgba: T

three doubles (p3), 2,000,000 records
                                      records       flat
fill                                     24.4        1.9 ms
fill, allocated                          92.4        0.0 MB
read every field, 10 passes              16.4       13.5 ms
the same, records in random order       176.2          - ms
update one field of each                 22.5        1.1 ms
update, allocated                        92.3        0.0 MB
update then minor GC                     51.3        4.2 ms
full GC with the data live               41.6        7.0 ms

four bytes (rgba), 2,000,000 records
                                      records       flat
fill                                     18.0        2.0 ms
fill, allocated                          91.5        0.0 MB
read every field, 10 passes              16.0       10.7 ms
the same, records in random order       153.1          - ms
update one field of each                 19.9        0.7 ms
update, allocated                        91.5        0.0 MB
update then minor GC                     51.8        3.6 ms
full GC with the data live               36.0        6.8 ms
```

```
Clozure Common Lisp Version 1.14 (v1.14) darwinarm64, Darwin arm64
flat p3: T, flat rgba: T

three doubles (p3), 2,000,000 records
                                      records       flat
fill                                    287.2       11.7 ms
fill, allocated                         183.1        0.0 MB
read every field, 10 passes              84.4       78.3 ms
the same, records in random order       415.6          - ms
update one field of each                364.9        8.2 ms
update, allocated                       122.1       30.5 MB
update then minor GC                    447.1       64.5 ms
full GC with the data live               57.5        7.3 ms

four bytes (rgba), 2,000,000 records
                                      records       flat
fill                                    183.9       14.5 ms
fill, allocated                          91.6        0.0 MB
read every field, 10 passes              66.5       55.8 ms
the same, records in random order       247.1          - ms
update one field of each                212.7        4.0 ms
update, allocated                        91.6        0.0 MB
update then minor GC                    262.2       49.8 ms
full GC with the data live               47.4        7.3 ms
```

```
ECL 26.5.5, Darwin arm64
flat p3: T, flat rgba: T

three doubles (p3), 2,000,000 records
                                      records       flat
fill                                     81.0       88.5 ms
fill, allocated                             -          - MB
read every field, 10 passes            1317.8     1399.7 ms
the same, records in random order      4786.8          - ms
update one field of each                217.0       74.2 ms
update, allocated                           -          - MB
update then minor GC                    238.5       97.5 ms
full GC with the data live               22.3        1.6 ms

four bytes (rgba), 2,000,000 records
                                      records       flat
fill                                     47.5       73.7 ms
fill, allocated                             -          - MB
read every field, 10 passes             660.3      484.0 ms
the same, records in random order      1936.3          - ms
update one field of each                201.4       37.7 ms
update, allocated                           -          - MB
update then minor GC                    220.9       55.6 ms
full GC with the data live               16.8        3.1 ms
```

```
Armed Bear Common Lisp 1.9.2, OpenJDK 27.0.1
flat p3: NIL, flat rgba: T

three doubles (p3), 2,000,000 records
                                      records       flat
fill                                     18.0       88.0 ms
fill, allocated                             -          - MB
read every field, 10 passes            2486.0     3699.0 ms
the same, records in random order      4194.0          - ms
update one field of each                512.0      631.0 ms
update, allocated                           -          - MB
update then minor GC                   1659.0     1664.0 ms
full GC with the data live              926.0      919.0 ms

four bytes (rgba), 2,000,000 records
                                      records       flat
fill                                     14.0      430.0 ms
fill, allocated                             -          - MB
read every field, 10 passes            1350.0       22.0 ms
the same, records in random order      3248.0          - ms
update one field of each                350.0      235.0 ms
update, allocated                           -          - MB
update then minor GC                   1416.0     1115.0 ms
full GC with the data live              899.0      839.0 ms
```

## A real type: music-theory pitches

music-theory 0.7.1 keeps `spelled-pitch` (letter, alteration, octave) as a value record, three bytes flat. 1,000,000 pitches on SBCL 2.6.11, value-protocol 0.2.5. The records column is also what music-theory 0.6.0 did.

```
                                            records       flat
fill                                           18.9        1.4 ms
fill, allocated                                45.8        0.0 MB
sum of MIDI numbers, fields, 10 passes          9.6        9.6 ms
the same through pitch-midi, 10 passes         63.6       82.0 ms
through pitch-midi, allocated, 1 pass           0.0       45.8 MB
octave up, then down                           16.4        1.0 ms
octave up, then down, allocated                91.6        0.0 MB
transpose-pitch M2 up, then down               81.7       69.8 ms
transpose-pitch, allocated                     91.5      183.1 MB
full GC with the data live                     20.0        7.1 ms
```

- Fill is 13 times faster, an octave shift 16 times, a full GC 3 times. No allocation in either.
- Reading fields is level with records in allocation order, their best case.
- Passing an element to `pitch-midi` or `transpose-pitch` builds a record for the call: no gain there.
- Storage: 3 MB flat against 54 MB.
- On ABCL pitches are stored boxed: it has no signed byte arrays.
- Field reads were 14.3 ms flat on value-protocol 0.2.3 and 10.7 ms on 0.2.4. 0.2.5 stops re-checking the field type on loop reads, since every write checked it.

Code: `bench/bench.lisp` in [music-theory](https://github.com/egao1980/music-theory).

## Earlier numbers

- 0.2.3: see the read table above; the other rows are within noise of this report.
- 0.2.2, SBCL: fill 23 / 3 ms, update 24 / 1 ms, full GC 44 / 8 ms.
- 0.1.0 filled with `(setf (p3-vref v i) (p3 …))`, which built each record first: 47 ms flat.
