package main

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"sync/atomic"
	"testing"
	"time"

	"github.com/metacubex/mihomo/adapter/provider"
	"github.com/metacubex/mihomo/common/utils"
	C "github.com/metacubex/mihomo/constant"
	P "github.com/metacubex/mihomo/constant/provider"
	ruleprovider "github.com/metacubex/mihomo/rules/provider"
)

// Feed the ArkTS parser real mihomo provider JSON, including a reachable node
// whose most recent HTTP status failed the configured provider check.
func TestLexiProviderFrames(t *testing.T) {
	var status atomic.Int32
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.WriteHeader(int(status.Load()))
	}))
	defer server.Close()

	proxies := []C.Proxy{namedProxy("Test OK"), namedProxy("Status mismatch"), namedProxy("Untested")}
	expected, err := utils.NewUnsignedRanges[uint16]("204")
	if err != nil {
		t.Fatal(err)
	}
	hc := provider.NewHealthCheck(proxies, server.URL, 3000, 0, true, expected)
	p, err := provider.NewInlineProvider("Local", nil, func(_ []byte) ([]C.Proxy, error) {
		return proxies, nil
	}, hc)
	if err != nil {
		t.Fatal(err)
	}
	defer p.Close()
	for i, code := range []int{204, 200} {
		status.Store(int32(code))
		ctx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
		_, err := proxies[i].URLTest(ctx, server.URL, expected)
		cancel()
		if err != nil {
			t.Fatal(err)
		}
		if proxies[i].AliveForTestUrl(server.URL) != (code == 204) {
			t.Fatalf("unexpected state for HTTP %d", code)
		}
	}
	r := ruleprovider.NewInlineProvider("Demo", P.Domain, []string{"+.example.test", "local.test"}, nil)
	for _, frame := range []map[string]any{{"Local": p}, {"Demo": r}} {
		raw, err := json.Marshal(map[string]any{"providers": frame})
		if err != nil {
			t.Fatal(err)
		}
		t.Logf("LEXI_PROVIDER %s", raw)
	}
}
