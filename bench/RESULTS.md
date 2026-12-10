# Benchmark report

2026-12-10, value-protocol 0.2.3, Apple Silicon Mac (darwin/arm64).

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
| fill, p3 | 13x | 24x | 1.0x | 0.4x |
| fill, rgba | 9x | 14x | 0.6x | 0.03x |
| read every field, p3 | 1.0x | 0.8x | 0.75x | 0.7x |
| read every field, rgba | 0.9x | 0.65x | 1.1x | 0.1x |
| update one field, p3 | 17x | 45x | 3.4x | 0.8x |
| update one field, rgba | 33x | 61x | 12x | 2.9x |
| update then minor GC, p3 | 11x | 7x | 2.7x | 1.0x |
| update then minor GC, rgba | 12x | 5x | 6.6x | 1.4x |
| full GC with the data live, p3 | 5x | 7x | 13x | 1.0x |
| full GC with the data live, rgba | 5x | 6x | 4x | 1.2x |

What it shows:

- **SBCL and CCL**: fills and updates are 9 to 60 times faster and allocate nothing (92 MB a pass with records). A full GC with the data live is 5 to 7 times faster.
- **Reads** gain nothing. SBCL is level. CCL is 20 to 35% slower flat, ECL 25% slower for doubles.
- **ECL**: updates and GC gain, fills and reads do not. Doubles are boxed on every read and write there.
- **ABCL**: flat storage loses almost everywhere. It has no specialised array for doubles, so `p3` falls back to boxed storage (`flat-p` is NIL), and byte arrays read 10 times slower than records. Use records on ABCL.
- An update of a record vector builds a new record for each element. That is where the time and the minor-GC cost go.

## What is measured

| Row | Records | Flat |
|---|---|---|
| fill | `(setf (svref v i) (p3 …))` | `(p3-vset v i …)` |
| read every field | `svref`, then the readers | `do-value-vector` |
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
fill                                     27.4        2.1 ms
fill, allocated                          92.3        0.0 MB
read every field, 10 passes              16.6       17.4 ms
update one field of each                 24.2        1.4 ms
update, allocated                        92.3        0.0 MB
update then minor GC                     46.0        4.2 ms
full GC with the data live               36.4        7.1 ms

four bytes (rgba), 2,000,000 records
                                      records       flat
fill                                     18.6        2.0 ms
fill, allocated                          91.5        0.0 MB
read every field, 10 passes              16.2       18.0 ms
update one field of each                 23.3        0.7 ms
update, allocated                        91.5        0.0 MB
update then minor GC                     43.5        3.5 ms
full GC with the data live               36.4        6.8 ms
```

```
Clozure Common Lisp Version 1.14 (v1.14) darwinarm64, Darwin arm64
flat p3: T, flat rgba: T

three doubles (p3), 2,000,000 records
                                      records       flat
fill                                    282.4       11.6 ms
fill, allocated                         183.1        0.0 MB
read every field, 10 passes              83.0      101.7 ms
update one field of each                363.3        8.1 ms
update, allocated                       122.1        0.0 MB
update then minor GC                    436.2       63.2 ms
full GC with the data live               56.3        8.1 ms

four bytes (rgba), 2,000,000 records
                                      records       flat
fill                                    188.6       13.9 ms
fill, allocated                          91.6        0.0 MB
read every field, 10 passes              67.5      104.5 ms
update one field of each                213.2        3.5 ms
update, allocated                        91.6        0.0 MB
update then minor GC                    258.4       52.0 ms
full GC with the data live               46.1        8.3 ms
```

```
ECL 26.5.5, Darwin arm64
flat p3: T, flat rgba: T

three doubles (p3), 2,000,000 records
                                      records       flat
fill                                     89.3       87.8 ms
fill, allocated                             -          - MB
read every field, 10 passes            1335.5     1778.3 ms
update one field of each                212.1       62.3 ms
update, allocated                           -          - MB
update then minor GC                    235.5       85.8 ms
full GC with the data live               20.5        1.6 ms

four bytes (rgba), 2,000,000 records
                                      records       flat
fill                                     47.7       73.4 ms
fill, allocated                             -          - MB
read every field, 10 passes             663.5      628.1 ms
update one field of each                201.6       17.4 ms
update, allocated                           -          - MB
update then minor GC                    215.8       32.6 ms
full GC with the data live               15.7        3.7 ms
```

```
Armed Bear Common Lisp 1.9.2, OpenJDK 27.0.1
flat p3: NIL, flat rgba: T

three doubles (p3), 2,000,000 records
                                      records       flat
fill                                     31.0       80.0 ms
fill, allocated                             -          - MB
read every field, 10 passes            2489.0     3710.0 ms
update one field of each                523.0      665.0 ms
update, allocated                           -          - MB
update then minor GC                   1562.0     1605.0 ms
full GC with the data live              790.0      764.0 ms

four bytes (rgba), 2,000,000 records
                                      records       flat
fill                                     15.0      455.0 ms
fill, allocated                             -          - MB
read every field, 10 passes            1558.0    14723.0 ms
update one field of each                369.0      128.0 ms
update, allocated                           -          - MB
update then minor GC                   1206.0      893.0 ms
full GC with the data live              784.0      669.0 ms
```

## A real type: music-theory pitches

music-theory 0.7.0 keeps `spelled-pitch` (letter, alteration, octave) as a value record, three bytes flat. 1,000,000 pitches on SBCL 2.6.11. The records column is also what 0.6.0 did.

```
                                            records       flat
fill                                           11.0        2.1 ms
fill, allocated                                45.8        0.0 MB
sum of MIDI numbers, fields, 10 passes          9.2       14.4 ms
the same through pitch-midi, 10 passes         63.2       85.6 ms
through pitch-midi, allocated, 1 pass           0.0       45.8 MB
octave up, then down                           17.7        1.1 ms
octave up, then down, allocated                91.6        0.0 MB
transpose-pitch M2 up, then down               82.1       69.7 ms
transpose-pitch, allocated                     91.5      183.1 MB
full GC with the data live                     22.9        7.5 ms
```

- Fill is 5 times faster, an octave shift 16 times, a full GC 3 times. No allocation in either.
- Reading fields is about 50% slower flat (three byte arrays against one object).
- Passing an element to a library function (`pitch-midi`, `transpose-pitch`) builds a record for the call: 46 MB a pass, and no gain in time (`pitch-midi` is a third slower). SBCL does not remove that allocation.
- Storage: 3 MB flat against 54 MB (46 MB of records plus the 8 MB vector).

Code: `bench/bench.lisp` in [music-theory](https://github.com/egao1980/music-theory).

## Earlier numbers

- 0.2.2, SBCL, same machine: fill 23 / 3 ms, update 24 / 1 ms, full GC 44 / 8 ms. Same picture.
- 0.1.0 filled with `(setf (p3-vref v i) (p3 …))`, which built each record first: 47 ms flat.
