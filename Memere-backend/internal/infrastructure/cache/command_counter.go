package cache

import (
	"context"
	"net"
	"sync/atomic"

	redis "github.com/redis/go-redis/v9"
)

// commandsSent counts every command this process sends to Redis since it
// started (pipelines count each command inside them). It is an in-memory
// counter, so it costs no extra Redis calls. Managed Redis plans such as Upstash
// bill or cap by commands, so the admin usage page projects a monthly number
// from it.
var commandsSent atomic.Int64

// CommandsSent returns the number of Redis commands sent since the process
// started.
func CommandsSent() int64 { return commandsSent.Load() }

// commandCounter is a go-redis hook that bumps commandsSent.
type commandCounter struct{}

func (commandCounter) DialHook(next redis.DialHook) redis.DialHook {
	return func(ctx context.Context, network, addr string) (net.Conn, error) {
		return next(ctx, network, addr)
	}
}

func (commandCounter) ProcessHook(next redis.ProcessHook) redis.ProcessHook {
	return func(ctx context.Context, cmd redis.Cmder) error {
		commandsSent.Add(1)
		return next(ctx, cmd)
	}
}

func (commandCounter) ProcessPipelineHook(next redis.ProcessPipelineHook) redis.ProcessPipelineHook {
	return func(ctx context.Context, cmds []redis.Cmder) error {
		commandsSent.Add(int64(len(cmds)))
		return next(ctx, cmds)
	}
}
