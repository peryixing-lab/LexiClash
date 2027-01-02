package main

import (
	"encoding/json"
	"io"
	"net"
	"net/netip"
	"testing"
	"time"

	"github.com/metacubex/mihomo/adapter/outbound"
	C "github.com/metacubex/mihomo/constant"
	rules "github.com/metacubex/mihomo/rules/common"
	"github.com/metacubex/mihomo/tunnel/statistic"
)

// Use the same counters and JSON as GET /connections, with an in-memory pipe.
// node scripts/test-runtime.cjs --native-traffic consumes the emitted frames.
func TestLexiTrafficFrames(t *testing.T) {
	manager := new(statistic.Manager)
	snapshot := func(up, down int64, count int) {
		frame := manager.Snapshot()
		if frame.UploadTotal != up || frame.DownloadTotal != down || len(frame.Connections) != count {
			t.Fatalf("unexpected totals (%d, %d), connections %d", frame.UploadTotal, frame.DownloadTotal, len(frame.Connections))
		}
		data, err := json.Marshal(frame)
		if err != nil {
			t.Fatal(err)
		}
		t.Logf("LEXI_TRAFFIC %s", data)
	}
	local, remote := net.Pipe()
	defer remote.Close()
	if err := remote.SetDeadline(time.Now().Add(5 * time.Second)); err != nil {
		t.Fatal(err)
	}
	wrapped := outbound.NewConn(local, outbound.NewDirectWithOption(outbound.DirectOption{Name: "Demo Exit"}))
	wrapped.AppendToChains(outbound.NewDirectWithOption(outbound.DirectOption{Name: "Demo Group"}))
	meta := &C.Metadata{
		Type: C.TUN, NetWork: C.TCP, Host: "service.example.test",
		SrcIP: netip.MustParseAddr("192.0.2.4"), SrcPort: 9001,
		DstIP: netip.MustParseAddr("2001:db8::4"), DstPort: 8443, DstIPASN: "AS64500",
		Process: "QA", InName: "Tun",
	}
	tracker := statistic.NewTCPTracker(wrapped, manager, meta, rules.NewDomainSuffix("example.test", "Demo Group"), 0, 0, true)
	t.Cleanup(func() { _ = local.Close() })
	snapshot(0, 0, 1)
	transfer := func(writer io.Writer, reader io.Reader, count int) {
		done := make(chan error, 1)
		go func() { _, err := writer.Write(make([]byte, count)); done <- err }()
		if _, err := io.ReadFull(reader, make([]byte, count)); err != nil {
			t.Fatal(err)
		}
		if err := <-done; err != nil {
			t.Fatal(err)
		}
	}
	transfer(tracker, remote, 512)
	transfer(remote, tracker, 4096)
	snapshot(512, 4096, 1)
	if err := tracker.Close(); err != nil {
		t.Fatal(err)
	}
	manager.PushDownloaded("DIRECT", 2048)
	snapshot(512, 6144, 0)
	manager.ResetStatistic()
	snapshot(0, 0, 0)
}
