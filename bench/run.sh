#!/usr/bin/env bash
# Run the benchmark on each Lisp named (default: sbcl ccl ecl abcl), one at a time.
#   bench/run.sh [lisp...]      output: bench/out-<lisp>.txt
# Needs cl-repo, which starts each Lisp with the dependencies of this project.
set -euo pipefail
cd "$(dirname "$0")/.."
lisps=("$@"); ((${#lisps[@]})) || lisps=(sbcl ccl ecl abcl)
cl-repo sync >/dev/null
for lisp in "${lisps[@]}"; do
  out="bench/out-$lisp.txt"
  # CCL comes from Roswell (ccl-bin); the others from PATH
  case "$lisp" in
    sbcl) run=(sbcl --non-interactive) quit="(sb-ext:exit)" ;;
    ccl)  run=(ros -L ccl-bin run -- --batch) quit="(ccl:quit)" ;;
    ecl)  run=(ecl) quit="(ext:quit)" ;;
    abcl) run=(abcl --noinform) quit="(ext:quit)" ;;
    *) echo "unknown Lisp: $lisp" >&2; exit 2 ;;
  esac
  echo "== $lisp → $out"
  # load once to compile, then time in a fresh process: on ABCL a run that
  # also compiles is several times slower (the JVM JIT state differs)
  cl-repo "${run[@]}" --eval '(require :asdf)' \
    --eval '(asdf:load-system "value-protocol/bench")' --eval "$quit" >/dev/null 2>&1 || true
  cl-repo "${run[@]}" --eval '(require :asdf)' \
    --eval '(asdf:load-system "value-protocol/bench")' \
    --eval '(value-protocol/bench:run)' --eval "$quit" 2>&1 \
    | sed -En '/^(SBCL|Clozure|ECL|Armed)/,$p' > "$out"
  cat "$out"
done
