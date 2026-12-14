package engine

import (
	"context"
	"sync"
	"time"
)

// Keep the extension's original ceiling. In split mode DNS and TCP
// each have a floor, so bursts of UDP/443 cannot block both.
const (
	maxFlows      = 128
	reservedFlows = 16
	maxWaiting    = 32
	dnsIdle       = 350 * time.Millisecond
	flowWait      = 500 * time.Millisecond
)

type flowClass int

const (
	streamFlow flowClass = iota
	datagramFlow
	resolverFlow
)

type flowBudget struct {
	mu      sync.Mutex
	active  [3]int
	waiting int
	changed chan struct{}
}

func (b *flowBudget) fits(class flowClass, split bool) bool {
	n := b.active
	n[class]++
	if split {
		// Avoid starving ordinary traffic with a burst of DNS requests.
		if n[resolverFlow] > maxFlows/2 && class == resolverFlow {
			return false
		}
		n[resolverFlow] = max(reservedFlows, n[resolverFlow])
		n[streamFlow] = max(reservedFlows, n[streamFlow])
	}
	return n[resolverFlow]+n[streamFlow]+n[datagramFlow] <= maxFlows
}

// Let a short burst wait for an idle socket to drain. Never queue
// unbounded readers or start a dial before admission.
func (b *flowBudget) acquire(ctx context.Context, class flowClass, split bool) bool {
	b.mu.Lock()
	defer b.mu.Unlock()
	var timer *time.Timer
	for ctx.Err() == nil {
		if b.fits(class, split) {
			b.active[class]++
			return true
		}
		if timer == nil {
			if !split || b.waiting >= maxWaiting {
				return false
			}
			b.waiting++
			timer = time.NewTimer(flowWait)
			defer func() { timer.Stop(); b.waiting-- }()
		}
		if b.changed == nil {
			b.changed = make(chan struct{})
		}
		wake := b.changed
		b.mu.Unlock()
		select {
		case <-wake:
			b.mu.Lock()
		case <-timer.C:
			b.mu.Lock()
			return false
		case <-ctx.Done():
			b.mu.Lock()
			return false
		}
	}
	return false
}

func (b *flowBudget) release(class flowClass) {
	b.mu.Lock()
	defer b.mu.Unlock()
	b.active[class]--
	if b.changed != nil {
		close(b.changed)
		b.changed = nil
	}
}
