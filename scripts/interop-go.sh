#!/bin/sh
# The Zell gRPC client against a grpc-go server (interop/go): the four
# method shapes in the direction grpcurl does not cover. Needs go (the
# grpc-go module comes from the module proxy) and a zell (ZELL=...,
# ZELL_TARGETS=... for a runtime).
set -eu
here=$(cd "$(dirname "$0")/.." && pwd)
ZELL=${ZELL:-zell}

cd "$here/interop"
"$ZELL" build -o interop-server > build.log 2>&1 || { cat build.log; exit 1; }

cd "$here/interop/go"
go build -o go-server . > build.log 2>&1 || { cat build.log; exit 1; }
rm -f port.txt
./go-server 2> port.txt &
pid=$!
trap 'kill $pid 2>/dev/null || true' EXIT

for _ in $(seq 1 300); do
    grep -q '^port' port.txt 2>/dev/null && break
    sleep 0.05
done
port=$(awk '/^port/{print $2}' port.txt)
[ -n "$port" ] || { echo "the go server did not start"; cat port.txt; exit 1; }

out=$("$here/interop/interop-server" client "http://127.0.0.1:$port")
want='say: hi! 2
count: 3
sum: sum 5
chat: echo:x'
if [ "$out" = "$want" ]; then
    echo "go interop: ok"
else
    echo "go interop: unexpected"
    echo "$out"
    exit 1
fi
