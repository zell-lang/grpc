# grpc

gRPC for [Zell](https://github.com/zell-lang/zell): unary calls over HTTP/2
with protobuf messages, real statuses in the trailers, deadlines and the
health service. Built on the stdlib (`net.http` HTTP/2, response trailers,
`Grpc-Timeout`) and [`protobuf`](https://github.com/zell-lang/protobuf) —
no generated stubs, the handlers are ordinary Zell functions.

```sh
zell add github.com/zell-lang/grpc@^1.0
```

```zell
import grpc
import protobuf

struct EchoRequest { @protobuf.Proto(1) Text string }
struct EchoReply   { @protobuf.Proto(1) Text string }

async func Say(c *grpc.Call, req EchoRequest) EchoReply! {
    return EchoReply{Text: req.Text + "!"}
}

// server
var s = grpc.NewServer()
s.Handle<EchoRequest, EchoReply>("test.Echo", "Say", Say)
var srv = http.Server{Addr: ":8080", Handler: s, H2C: true}

// client
var c = grpc.NewClient("http://127.0.0.1:8080")
var r = await c.Call<EchoRequest, EchoReply>("test.Echo", "Say", EchoRequest{Text: "hi"}, grpc.CallOptions{TimeoutMS: 1000})?
```

## What is covered

- **unary** calls; the request and the reply are protobuf messages
  (length-prefixed 5-byte frames, `content-type: application/grpc`);
- **server streaming**: `s.Stream<Q, R>(service, method, h)` with
  `st.Send(reply)`; the client reads the replies with
  `c.OpenStream<Q, R>(...).Recv()` until `io.EOF`, and a status returned
  after the first message travels in the final trailers;
- **client streaming**: `s.StreamIn<Q, R>(service, method, h)` where the
  handler reads `rs.Recv()` until `io.EOF` and returns the single reply;
  `c.OpenSend<Q, R>(...)` then `await Send(q)` and `CloseAndRecv()`. The
  request body streams through a channel-backed pipe — `Send` waits while
  it is full, so a long stream keeps bounded memory — and the server reads
  it incrementally under `StreamBodies`, from the buffered body otherwise;
- **gzip replies**: `s.UseGzip()` compresses messages of a kilobyte and up
  when the caller accepts gzip; the client decompresses unary and streamed
  replies;
- **reflection**: `grpc.reflection.v1alpha.ServerReflection` is registered
  on every server; descriptors come from the compiled-in `@Proto`
  metadata, so grpcurl lists, describes and calls without a `.proto`;
- **statuses**: handlers return `grpc.NotFound(...)`, `InvalidArgument`,
  `PermissionDenied`, ... — anything else is `UNKNOWN`; clients get a
  `*StatusError` (`CodeOf(err)`, `errors.As`). Messages travel
  percent-encoded in `grpc-message`;
- **deadlines**: `CallOptions.TimeoutMS` becomes `Grpc-Timeout`; the
  `net.http` deadline cancels the handler and the client sees
  `DEADLINE_EXCEEDED` (or `CANCELLED` when the handler unwinds first);
- **health**: `grpc.health.v1.Health/Check` is registered on every server;
  `Server.SetHealth(service, serving)` drives it;
- **metadata**: `CallOptions.Metadata` headers reach the handler as
  `Call.Metadata`.

## Interop

`scripts/interop.sh` runs [grpcurl](https://github.com/fullstorydev/grpcurl)
against `interop/server.zl` with `interop/echo.proto`: a successful call, a
server-streaming call (three messages), a client-streaming call (two
messages, one reply), a `NOT_FOUND` status and an `UNIMPLEMENTED` for a
method the server does not register. This is the acceptance test of the
wire format — pass `ZELL=...` and `ZELL_TARGETS=...` to test a local
toolchain.

## Not yet

interceptors, `grpc-web`, enum fields on decode (protobuf decodes enums in
neither direction yet).

## License

MIT
