package control

import (
	"context"
	"nova.local/engine/internal/agentlink"
)

func Request(data []byte) []byte { return agentlink.Do(context.Background(), data, nil) }
