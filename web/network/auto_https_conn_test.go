package network

import (
	"errors"
	"io"
	"net"
	"testing"
)

type errorConn struct {
	net.Conn
	err error
}

func (c errorConn) Read([]byte) (int, error) { return 0, c.err }

type dataAndErrorConn struct {
	net.Conn
	data []byte
	err  error
}

func (c *dataAndErrorConn) Read(buffer []byte) (int, error) {
	n := copy(buffer, c.data)
	c.data = c.data[n:]
	if len(c.data) == 0 {
		return n, c.err
	}
	return n, nil
}

func TestAutoHttpsConnPreservesInitialReadError(t *testing.T) {
	want := errors.New("read failed")
	conn := &AutoHttpsConn{Conn: errorConn{err: want}}
	buffer := make([]byte, 16)
	if _, err := conn.Read(buffer); !errors.Is(err, want) {
		t.Fatalf("first read error = %v, want %v", err, want)
	}
	if _, err := conn.Read(buffer); !errors.Is(err, want) {
		t.Fatalf("underlying read error = %v, want %v", err, want)
	}
}

func TestAutoHttpsConnReturnsDataBeforeInitialReadError(t *testing.T) {
	want := errors.New("read failed after data")
	source := &dataAndErrorConn{data: []byte("TLS"), err: want}
	conn := &AutoHttpsConn{Conn: source}
	buffer := make([]byte, 8)
	if n, err := conn.Read(buffer); err != nil || string(buffer[:n]) != "TLS" {
		t.Fatalf("first read = (%q, %v), want (TLS, nil)", buffer[:n], err)
	}
	if _, err := conn.Read(buffer); !errors.Is(err, want) {
		t.Fatalf("second read error = %v, want %v", err, want)
	}
}

func TestAutoHttpsConnReturnsBufferedDataBeforeEOF(t *testing.T) {
	server, client := net.Pipe()
	defer server.Close()
	defer client.Close()
	go func() {
		_, _ = server.Write([]byte("TLS"))
		_ = server.Close()
	}()
	conn := NewAutoHttpsConn(client)
	buffer := make([]byte, 8)
	n, err := conn.Read(buffer)
	if err != nil || string(buffer[:n]) != "TLS" {
		t.Fatalf("first read = (%q, %v), want (TLS, nil)", buffer[:n], err)
	}
	_, err = conn.Read(buffer)
	if !errors.Is(err, io.EOF) {
		t.Fatalf("second read error = %v, want EOF", err)
	}
}
