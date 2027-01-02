package main

import (
	"encoding/json"
	"os"
	"testing"

	"github.com/metacubex/mihomo/config"
)

// Exercise the real selector and DNS routing choices without opening a tunnel.
func TestLexiArkChoice(t *testing.T) {
	input := os.Getenv("LEXI_TEST_PROXY_CHOICE")
	if input == "" {
		t.Skip("requires ArkTS route snapshots")
	}
	setupArkTestGeodata(t)
	var snapshots []string
	if err := json.Unmarshal([]byte(input), &snapshots); err != nil || len(snapshots) != 3 {
		t.Fatalf("invalid fixture list: %v", err)
	}
	for i, text := range snapshots {
		raw, err := config.UnmarshalRawConfig([]byte(text))
		if err != nil {
			t.Fatal(err)
		}
		raw.GeoXUrl = config.RawGeoXUrl{}
		cfg, err := config.ParseRawConfig(raw)
		if err != nil {
			t.Fatal(err)
		}
		if len(cfg.DNS.NameServer) == 0 {
			t.Fatal("missing nameserver")
		}
		exit, west := "Hill", "Hill"
		if i == 2 { // The replacement subscription no longer contains Hill.
			exit, west = "North", "Lake"
		}
		want := map[string]string{
			"GLOBAL": exit, "Main": "North", "West": west,
			cfg.DNS.NameServer[0].ProxyName: exit,
		}
		if len(want) != 4 || cfg.DNS.NameServer[0].ProxyName == "" {
			t.Fatal("expected a dedicated DNS selector")
		}
		for pass := 0; pass < 2; pass++ {
			if pass == 1 {
				config.ApplyLexiClashSelections(cfg)
			}
			for name, selected := range want {
				proxy := cfg.Proxies[name]
				if proxy == nil {
					t.Fatalf("missing selector %q", name)
				}
				data, err := proxy.MarshalJSON()
				if err != nil {
					t.Fatal(err)
				}
				var result struct{ Now string }
				if err := json.Unmarshal(data, &result); err != nil {
					t.Fatal(err)
				}
				if result.Now != selected {
					t.Fatalf("case %d pass %d: %s selected %q, want %q", i, pass, name, result.Now, selected)
				}
			}
		}
	}
}
