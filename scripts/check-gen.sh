#!/bin/sh
# Generates the stubs of interop/echo.proto with grpc-gen and type-checks
# them against the grpc package (generator/check). Needs a zell (ZELL=...,
# ZELL_TARGETS=... for a runtime).
set -eu
here=$(cd "$(dirname "$0")/.." && pwd)
ZELL=${ZELL:-zell}

cd "$here/generator"
"$ZELL" build -o grpc-gen > build.log 2>&1 || { cat build.log; exit 1; }
./grpc-gen ../interop/echo.proto check/src/echo_gen.zl gencheck

cd "$here/generator/check"
"$ZELL" check > check.log 2>&1 || { cat check.log; exit 1; }
rm -f check.log
echo "generated stubs compile"
