// The grpc-go side of scripts/interop-go.sh: test.Echo from echo.proto,
// with the protobuf bytes of the two small messages coded by hand, so no
// protoc-generated code is needed.
package main

import (
	"context"
	"fmt"
	"io"
	"net"
	"os"

	"google.golang.org/grpc"
)

type echoRequest struct{ Text string }

type echoReply struct {
	Text  string
	Count int32
}

// ---- proto3 wire for the two messages ---------------------------------------

func appendVarint(b []byte, v uint64) []byte {
	for v >= 128 {
		b = append(b, byte(v)|0x80)
		v >>= 7
	}
	return append(b, byte(v))
}

func readVarint(b []byte, i *int) uint64 {
	var v uint64
	var s uint
	for {
		c := b[*i]
		*i = *i + 1
		v |= uint64(c&0x7f) << s
		if c < 0x80 {
			return v
		}
		s += 7
	}
}

func (m *echoReply) encode() []byte {
	var b []byte
	if m.Text != "" {
		b = appendVarint(b, 0x0a)
		b = appendVarint(b, uint64(len(m.Text)))
		b = append(b, m.Text...)
	}
	if m.Count != 0 {
		b = appendVarint(b, 0x10)
		b = appendVarint(b, uint64(int32(m.Count)))
	}
	return b
}

func (m *echoRequest) decode(b []byte) error {
	i := 0
	for i < len(b) {
		key := readVarint(b, &i)
		field, wt := key>>3, key&7
		switch {
		case field == 1 && wt == 2:
			n := int(readVarint(b, &i))
			if i+n > len(b) {
				return fmt.Errorf("truncated text")
			}
			m.Text = string(b[i : i+n])
			i += n
		case wt == 0:
			_ = readVarint(b, &i)
		case wt == 1:
			i += 8
		case wt == 2:
			n := int(readVarint(b, &i))
			i += n
		case wt == 5:
			i += 4
		default:
			return fmt.Errorf("cannot skip wire type %d", wt)
		}
	}
	return nil
}

// ---- a codec that hands the bytes to the messages above ---------------------

type rawCodec struct{}

func (rawCodec) Name() string { return "proto" }

func (rawCodec) Marshal(v interface{}) ([]byte, error) {
	if m, ok := v.(*echoReply); ok {
		return m.encode(), nil
	}
	return nil, fmt.Errorf("rawCodec: cannot marshal %T", v)
}

func (rawCodec) Unmarshal(data []byte, v interface{}) error {
	if m, ok := v.(*echoRequest); ok {
		return m.decode(data)
	}
	return fmt.Errorf("rawCodec: cannot unmarshal %T", v)
}

// ---- the test.Echo service --------------------------------------------------

func sayHandler(srv interface{}, ctx context.Context, dec func(interface{}) error, _ grpc.UnaryServerInterceptor) (interface{}, error) {
	var req echoRequest
	if err := dec(&req); err != nil {
		return nil, err
	}
	if req.Text == "" {
		return nil, fmt.Errorf("an empty echo")
	}
	return &echoReply{Text: req.Text + "!", Count: int32(len(req.Text))}, nil
}

func countHandler(srv interface{}, stream grpc.ServerStream) error {
	var req echoRequest
	if err := stream.RecvMsg(&req); err != nil {
		return err
	}
	for i := 0; i < len(req.Text); i++ {
		if err := stream.SendMsg(&echoReply{Text: req.Text, Count: int32(i)}); err != nil {
			return err
		}
	}
	return nil
}

func sumHandler(srv interface{}, stream grpc.ServerStream) error {
	total := 0
	for {
		var req echoRequest
		err := stream.RecvMsg(&req)
		if err == io.EOF {
			return stream.SendMsg(&echoReply{Text: "sum", Count: int32(total)})
		}
		if err != nil {
			return err
		}
		total += len(req.Text)
	}
}

func chatHandler(srv interface{}, stream grpc.ServerStream) error {
	for {
		var req echoRequest
		err := stream.RecvMsg(&req)
		if err == io.EOF {
			return nil
		}
		if err != nil {
			return err
		}
		if err := stream.SendMsg(&echoReply{Text: "echo:" + req.Text}); err != nil {
			return err
		}
	}
}

var echoService = grpc.ServiceDesc{
	ServiceName: "test.Echo",
	HandlerType: (*any)(nil),
	Methods: []grpc.MethodDesc{
		{MethodName: "Say", Handler: sayHandler},
	},
	Streams: []grpc.StreamDesc{
		{StreamName: "Count", Handler: countHandler, ServerStreams: true},
		{StreamName: "Sum", Handler: sumHandler, ClientStreams: true},
		{StreamName: "Chat", Handler: chatHandler, ServerStreams: true, ClientStreams: true},
	},
}

func main() {
	lis, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		panic(err)
	}
	srv := grpc.NewServer(grpc.ForceServerCodec(rawCodec{}))
	srv.RegisterService(&echoService, struct{}{})
	fmt.Fprintf(os.Stderr, "port %d\n", lis.Addr().(*net.TCPAddr).Port)
	if err := srv.Serve(lis); err != nil {
		panic(err)
	}
}
