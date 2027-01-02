package main

import (
	"encoding/json"
	"os"
	"reflect"
	"testing"

	"github.com/metacubex/mihomo/config"
	C "github.com/metacubex/mihomo/constant"
)

// Node fixtures use loopback literal addresses. Never launch listeners or probe a proxy.
func TestLexiArkNodes(t *testing.T) {
	yaml := os.Getenv("LEXI_TEST_NODES")
	if yaml == "" {
		t.Skip("requires the ArkTS node edit fixture")
	}
	home := C.Path.HomeDir()
	C.SetHomeDir(t.TempDir())
	t.Cleanup(func() { C.SetHomeDir(home) })
	checkEditedNodes(t, yaml, map[string]string{
		"Lake": "127.0.0.1:8100", "Lake (2)": "127.0.0.1:8200", "One (2)": "127.0.0.1:8201",
	}, map[string][]string{
		"One": {"Lake", "DIRECT"}, "Two": {"Lake (2)", "One (2)", "End", "DIRECT"},
	})
	if staged := os.Getenv("LEXI_TEST_NODE_GROUPS"); staged != "" {
		checkEditedNodes(t, staged, map[string]string{
			"Lake (2)": "127.0.0.1:8300", "One (2)": "127.0.0.1:8302",
			"Fixed": "127.0.0.1:8303", "Auto": "127.0.0.1:8304",
		}, map[string][]string{
			"One": {"Fixed", "Auto", "Lake", "DIRECT"}, "Two": {"One (2)", "Lake (2)", "End", "DIRECT"},
		})
	}
}

func checkEditedNodes(t *testing.T, yaml string, endpoints map[string]string, groups map[string][]string) {
	t.Helper()
	raw, err := config.UnmarshalRawConfig([]byte(yaml))
	if err != nil {
		t.Fatal(err)
	}
	raw.GeoXUrl = config.RawGeoXUrl{}
	cfg, err := config.ParseRawConfig(raw)
	if err != nil {
		t.Fatal(err)
	}
	for name, address := range endpoints {
		node := cfg.Proxies[name]
		if node == nil || node.Addr() != address {
			t.Fatalf("unexpected address for %q", name)
		}
	}
	for name, members := range groups {
		group := cfg.Proxies[name]
		if group == nil {
			t.Fatalf("missing %q group", name)
		}
		b, err := group.MarshalJSON()
		if err != nil {
			t.Fatal(err)
		}
		var result struct{ All []string }
		if err := json.Unmarshal(b, &result); err != nil {
			t.Fatal(err)
		}
		if !reflect.DeepEqual(result.All, members) {
			t.Fatalf("unexpected members in %q: %v", name, result.All)
		}
	}
}
