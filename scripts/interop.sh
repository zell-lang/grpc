#!/bin/sh
# Interop with grpcurl: the Zell server of interop/server.zl is called by
# gRPC's reference command-line client with the .proto of the service.
# Needs grpcurl and a zell (ZELL=..., ZELL_TARGETS=... for a runtime).
set -eu
here=$(cd "$(dirname "$0")/.." && pwd)
ZELL=${ZELL:-zell}

cd "$here/interop"
rm -f interop-server port.txt
"$ZELL" build -o interop-server > build.log 2>&1 || { cat build.log; exit 1; }

./interop-server 2> port.txt &
pid=$!
trap 'kill $pid 2>/dev/null || true' EXIT

for _ in $(seq 1 300); do
    grep -q '^port' port.txt 2>/dev/null && break
    sleep 0.05
done
port=$(awk '/^port/{print $2}' port.txt)
[ -n "$port" ] || { echo "the server did not start"; cat port.txt; exit 1; }

ok=0
out=$(grpcurl -plaintext -import-path . -proto echo.proto -d '{"text": "hi"}' "127.0.0.1:$port" test.Echo/Say)
if echo "$out" | grep -q '"hi!"' && echo "$out" | grep -q '"count": 2'; then
    ok=$((ok + 1))
    echo "Say: $out"
else
    echo "Say: unexpected $out"
fi

stream=$(grpcurl -plaintext -import-path . -proto echo.proto -d '{"text": "abc"}' "127.0.0.1:$port" test.Echo/Count)
# one JSON object per message (count 0 is a proto3 default and is not shown)
lines=$(printf '%s' "$stream" | grep -o '"text"' | wc -l | tr -d ' ')
if [ "$lines" -eq 3 ]; then
    ok=$((ok + 1))
    echo "count: $lines messages"
else
    echo "count: unexpected (messages=$lines) $stream"
fi

sum=$(printf '{"text": "ab"}\n{"text": "cde"}\n' | grpcurl -plaintext -import-path . -proto echo.proto -d @ "127.0.0.1:$port" test.Echo/Sum 2>&1 || true)
if echo "$sum" | grep -q '"sum"' && echo "$sum" | grep -q '"count": 5'; then
    ok=$((ok + 1))
    echo "sum: $(echo "$sum" | tr '\n' ' ' | head -c 80)"
else
    echo "sum: unexpected $sum"
fi

chat=$(printf '{"text": "a"}\n{"text": "b"}\n' | grpcurl -plaintext -import-path . -proto echo.proto -d @ "127.0.0.1:$port" test.Echo/Chat 2>&1 || true)
if echo "$chat" | grep -q '"echo:a"' && echo "$chat" | grep -q '"echo:b"'; then
    ok=$((ok + 1))
    echo "chat: $(echo "$chat" | grep -o '"echo:[ab]"' | tr '\n' ' ')"
else
    echo "chat: unexpected $chat"
fi

listed=$(grpcurl -plaintext "127.0.0.1:$port" list 2>&1 || true)
if echo "$listed" | grep -q 'test.Echo'; then
    ok=$((ok + 1))
    echo "list: $listed"
else
    echo "list unexpected: $listed"
fi

nopro=$(grpcurl -plaintext -d '{"text": "hi"}' "127.0.0.1:$port" test.Echo/Say 2>&1 || true)
if echo "$nopro" | grep -q '"hi!"'; then
    ok=$((ok + 1))
    echo "reflected call: $nopro"
else
    echo "reflected call unexpected: $nopro"
fi

err=$(grpcurl -plaintext -import-path . -proto echo.proto -d '{"text": ""}' "127.0.0.1:$port" test.Echo/Say 2>&1 || true)
if echo "$err" | grep -q 'NotFound'; then
    ok=$((ok + 1))
    echo "not found: $(echo "$err" | tr '\n' ' ' | head -c 120)"
else
    echo "status: unexpected $err"
fi

unimpl=$(grpcurl -plaintext -import-path . -proto echo.proto -d '{"text": "x"}' "127.0.0.1:$port" test.Echo/Missing 2>&1 || true)
if echo "$unimpl" | grep -q 'Unimplemented'; then
    ok=$((ok + 1))
    echo "unimplemented: $(echo "$unimpl" | tr '\n' ' ' | head -c 120)"
else
    echo "unimplemented: unexpected $unimpl"
fi

echo "interop: $ok/8"
[ "$ok" -eq 8 ]
