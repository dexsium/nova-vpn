// Package policy is shared by the editor and PacketTunnel. It has no network access.
package policy

import (
	"encoding/json"
	"errors"
	"go4.org/netipx"
	"golang.org/x/net/idna"
	"net/netip"
	"strings"
)

const Limit = 30000
const MaxBytes = 2 << 20

type Snapshot struct {
	Version int64    `json:"version"`
	Enabled bool     `json:"enabled"`
	Domains []string `json:"domains"`
	IPs     []string `json:"ips"`
}

type Rules struct {
	Version int64
	Enabled bool
	names   map[string]struct{}
	ips     *netipx.IPSet
}

func (r *Rules) HasNames() bool       { return len(r.names) > 0 }
func (r *Rules) IP(a netip.Addr) bool { return r.ips != nil && r.ips.Contains(a) }
func (r *Rules) Domain(host string) bool {
	if len(r.names) == 0 {
		return false
	}
	domain, err := Domain(host)
	if err != nil {
		return false
	}
	for {
		if _, ok := r.names[domain]; ok {
			return true
		}
		i := strings.IndexByte(domain, '.')
		if i < 0 {
			return false
		}
		domain = domain[i+1:]
	}
}

var invalid = errors.New("invalid routing snapshot")
var badName = errors.New("Нужен домен без URL, порта или маски")

func Domain(value string) (string, error) {
	if len(value) > 1024 || strings.ContainsAny(value, ":/?*#@%[]\\") {
		return "", badName
	}
	s, e := idna.Lookup.ToASCII(value)
	s = strings.TrimSuffix(strings.ToLower(s), ".")
	if e != nil || s == "" || len(s) > 253 || strings.Trim(s, "0123456789.") == "" {
		return "", badName
	}
	for _, label := range strings.Split(s, ".") {
		if label == "" || len(label) > 63 || label[0] == '-' || label[len(label)-1] == '-' {
			return "", badName
		}
		for _, c := range label {
			if !(c >= 'a' && c <= 'z' || c >= '0' && c <= '9' || c == '-') {
				return "", badName
			}
		}
	}
	return s, nil
}

func address(s string) (netip.Addr, error) {
	a, e := netip.ParseAddr(strings.TrimSpace(s))
	if e != nil || a.Zone() != "" {
		return netip.Addr{}, errors.New("Нужен IPv4 или IPv6 без порта и зоны")
	}
	return a, nil
}
func network(value string, b *netipx.IPSetBuilder) (string, error) {
	var span netipx.IPRange
	switch {
	case strings.Contains(value, "-"):
		first, last, _ := strings.Cut(value, "-")
		a, e := address(first)
		if e != nil {
			return "", e
		}
		z, e := address(last)
		if e != nil {
			return "", e
		}
		if a.BitLen() != z.BitLen() {
			return "", errors.New("У границ разные версии IP")
		}
		if a.Compare(z) > 0 {
			return "", errors.New("Конец диапазона меньше начала")
		}
		span = netipx.IPRangeFrom(a, z)
	case strings.Contains(value, "/"):
		p, e := netip.ParsePrefix(value)
		if e != nil {
			return "", errors.New("Неверный адрес или длина префикса CIDR")
		}
		if p.Bits() == 0 && p != p.Masked() {
			return "", errors.New("Для /0 нужен явный нулевой адрес сети")
		}
		span = netipx.RangeOfPrefix(p.Masked())
	default:
		a, e := address(value)
		if e != nil {
			return "", e
		}
		span = netipx.IPRangeFrom(a, a)
	}
	if !span.IsValid() {
		return "", invalid
	}
	if b != nil {
		b.AddRange(span)
	}
	if span.From() == span.To() {
		return span.From().String(), nil
	}
	if p, ok := span.Prefix(); ok {
		return p.String(), nil
	}
	return span.String(), nil
}

type Issue struct {
	Line   int    `json:"line"`
	Reason string `json:"reason"`
}
type Report struct {
	Values     []string `json:"values"`
	Issues     []Issue  `json:"issues"`
	Duplicates int      `json:"duplicates"`
}

func Parse(kind, raw string, existing []string) Report {
	out := Report{Values: []string{}, Issues: []Issue{}}
	seen := make(map[string]bool, len(existing))
	for _, s := range existing {
		seen[s] = true
	}
	raw = strings.ReplaceAll(strings.ReplaceAll(raw, "\r\n", "\n"), "\r", "\n")
	for i, line := range strings.Split(raw, "\n") {
		s := strings.TrimSpace(strings.TrimPrefix(line, "\uFEFF"))
		if s == "" || strings.HasPrefix(s, "#") || strings.HasPrefix(s, "//") || strings.HasPrefix(s, ";") {
			continue
		}
		for _, mark := range []string{" #", "\t#", " //", " ;"} {
			s, _, _ = strings.Cut(s, mark)
		}
		s = strings.TrimSpace(s)
		var v string
		var e error
		switch kind {
		case "domains":
			v, e = Domain(s)
		case "ips":
			v, e = network(s, nil)
		default:
			e = invalid
		}
		if e != nil {
			out.Issues = append(out.Issues, Issue{i + 1, e.Error()})
			continue
		}
		if seen[v] {
			out.Duplicates++
			continue
		}
		if len(seen) >= Limit {
			out.Issues = append(out.Issues, Issue{i + 1, "Превышен лимит записей"})
			continue
		}
		seen[v] = true
		out.Values = append(out.Values, v)
	}
	return out
}
func Compile(data []byte) (*Rules, error) {
	var s Snapshot
	if len(data) > MaxBytes || json.Unmarshal(data, &s) != nil || s.Version < 1 || s.Domains == nil || s.IPs == nil || len(s.Domains) > Limit || len(s.IPs) > Limit {
		return nil, invalid
	}
	r := &Rules{Version: s.Version, Enabled: s.Enabled, names: make(map[string]struct{}, len(s.Domains))}
	for _, name := range s.Domains {
		v, e := Domain(name)
		if e != nil || v != name {
			return nil, invalid
		}
		r.names[v] = struct{}{}
	}
	var b netipx.IPSetBuilder
	for _, ip := range s.IPs {
		v, e := network(ip, &b)
		if e != nil || v != ip {
			return nil, invalid
		}
	}
	set, e := b.IPSet()
	if e != nil {
		return nil, invalid
	}
	r.ips = set
	return r, nil
}
