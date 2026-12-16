package engine

import (
	"context"
	"crypto/x509"
	"time"
)

// Wire values used by the dashboard only. Legacy "first bytes received"
// messages (0 or 1) can never produce a positive status.
const (
	internetChecking = iota
	internetUnconfirmed
	internetPartial
	internetVerified
	secondControlHost = "www.gstatic.com"
	checkDeadline     = 12 * time.Second
)

type internetCheck struct {
	tag               string
	cancel            context.CancelFunc
	deadline, expires time.Time
	completed, passed int
}

// Called with the route lock held. Results from retired paths cannot update
// the next path, even if a transport finishes after cancellation.
func (s *routeState) invalidatePath() {
	s.reply = nil
	if s.health != nil {
		s.health.cancel()
		s.health = nil
	}
}

func (c *internetCheck) status(now time.Time) int {
	if c.expires.IsZero() {
		if c.completed < 2 && now.Before(c.deadline) {
			return internetChecking
		}
		c.cancel()
		interval := 15 * time.Second
		if c.passed == 2 {
			interval = 30 * time.Second
		}
		c.expires = now.Add(interval)
	}
	return internetUnconfirmed + c.passed
}

// InternetStatus returns immediately on the provider's control queue.
// Only visible-dashboard polls start work. There is no background timer,
// no direct fallback and no dependency on the user's ping URL or agent.
func (t *Tunnel) InternetStatus(tag string, refresh bool) int {
	return t.internetStatus(tag, refresh, time.Now(), nil)
}

func (t *Tunnel) internetStatus(tag string, refresh bool, now time.Time, roots *x509.CertPool) int {
	s := &t.routes
	s.Lock()
	defer s.Unlock()
	if s.log.link == "offline" || t.ctx.Err() != nil || !tagFormat.MatchString(tag) {
		return internetUnconfirmed
	}
	if c := s.health; c != nil {
		if c.tag == tag {
			state := c.status(now)
			if state == internetChecking || (!refresh && now.Before(c.expires)) {
				return state
			}
		}
		c.cancel()
		s.health = nil
	}
	if !t.hasOutbound(tag) {
		return internetUnconfirmed
	}
	ctx, cancel := context.WithTimeout(t.ctx, checkDeadline)
	c := &internetCheck{tag: tag, cancel: cancel, deadline: now.Add(checkDeadline)}
	s.health = c
	for _, host := range []string{controlHost, secondControlHost} {
		go func() {
			r := t.checkSite(ctx, tag, host, roots)
			s.Lock()
			defer s.Unlock()
			if s.health != c || !c.expires.IsZero() {
				return
			}
			c.completed++
			if ctx.Err() == nil && r.Stage == "ok" && r.Tag == tag && r.Status == 204 && r.HTTPSMS > 0 {
				c.passed++
			}
			if c.completed == 2 {
				c.status(time.Now())
			}
		}()
	}
	return internetChecking
}
