package control

import (
	"encoding/json"
	"nova.local/engine/internal/policy"
)

func RouteList(data []byte) []byte {
	var req struct {
		Kind, Text string
		Existing   []string
	}
	if len(data) > 4*policy.MaxBytes || json.Unmarshal(data, &req) != nil {
		return nil
	}
	reply, _ := json.Marshal(policy.Parse(req.Kind, req.Text, req.Existing))
	return reply
}
func ValidateRules(data []byte) bool { _, err := policy.Compile(data); return err == nil }
