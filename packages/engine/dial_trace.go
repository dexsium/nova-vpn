package engine

import (
	"context"
	"crypto/tls"
	"crypto/x509"
	"errors"
	"io"
	"net"
	"strconv"
	"sync"
	"syscall"
	"time"
)

type dialStep struct {
	Attempt, OffsetMS, DurationMS int
	Stage, Code                   string
}
type dialTrace struct {
	mu        sync.Mutex
	start     time.Time
	attempt   int
	steps     []dialStep
	truncated bool
}

// This callback exists only for a single outbound check, never ordinary app flows.
func (d *dialTrace) observe(stage string) func(error) {
	start := time.Now()
	d.mu.Lock()
	if len(d.steps) >= 96 {
		d.truncated = true
		d.mu.Unlock()
		return func(error) {}
	}
	if stage == "transport" {
		d.attempt++
	}
	index := len(d.steps)
	d.steps = append(d.steps, dialStep{Attempt: d.attempt, OffsetMS: int(start.Sub(d.start).Milliseconds()), Stage: stage, Code: "pending"})
	d.mu.Unlock()
	return func(err error) {
		code := safeCode(err)
		d.mu.Lock()
		defer d.mu.Unlock()
		d.steps[index].DurationMS = int(time.Since(start).Milliseconds())
		d.steps[index].Code = code
	}
}

func (d *dialTrace) finish(r *outboundResult) {
	d.mu.Lock()
	defer d.mu.Unlock()
	r.Steps = append([]dialStep(nil), d.steps...)
	if d.truncated {
		r.Steps = append(r.Steps, dialStep{Stage: "limit", Code: "limit"})
	}
	if r.Stage != "tls" && r.Stage != "dispatch" && r.Stage != "timeout" {
		return
	}
	// core.Dial returns a local stream before Xray has finished its real dial.
	// Use the last transport attempt. A later successful retry supersedes failures.
	var transport, detail string
	for _, s := range r.Steps {
		if s.Attempt != d.attempt {
			continue
		}
		if s.Stage == "transport" {
			transport = s.Code
			continue
		}
		if s.Code == "ok" {
			detail = ""
		} else if s.Stage == "tcp" || s.Stage == "tls" || s.Stage == "reality" {
			detail = s.Stage
		}
	}
	if detail != "" && transport != "ok" {
		r.Stage = "node." + detail
	} else if transport != "" && transport != "ok" {
		r.Stage = "node.transport"
	} else if r.Stage == "tls" && (r.Code == "x509" || r.Code == "hostname" || r.Code == "untrusted") {
		r.Stage = "site.certificate"
	}
}

func safeCode(err error) string {
	if err == nil {
		return "ok"
	}
	var errno syscall.Errno
	var dns *net.DNSError
	var invalid x509.CertificateInvalidError
	var hostname x509.HostnameError
	var unknown x509.UnknownAuthorityError
	var alert tls.AlertError
	var timeout net.Error
	switch {
	case errors.As(err, &dns):
		return "DNS"
	case errors.As(err, &invalid):
		return "x509"
	case errors.As(err, &hostname):
		return "hostname"
	case errors.As(err, &unknown):
		return "untrusted"
	case errors.As(err, &alert):
		return "TLS " + strconv.Itoa(int(alert))
	case errors.Is(err, context.DeadlineExceeded), errors.As(err, &timeout) && timeout.Timeout():
		return "timeout"
	case errors.Is(err, context.Canceled):
		return "cancelled"
	case errors.As(err, &errno):
		return "POSIX " + strconv.Itoa(int(errno))
	case errors.Is(err, io.ErrUnexpectedEOF):
		return "UnexpectedEOF"
	case errors.Is(err, io.EOF):
		return "EOF"
	default:
		return "unknown"
	}
}
