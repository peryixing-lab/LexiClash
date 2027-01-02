package main

import (
	"net/netip"
	"os"
	"path/filepath"
	"testing"

	"github.com/metacubex/mihomo/component/geodata"
	"github.com/metacubex/mihomo/config"
	C "github.com/metacubex/mihomo/constant"
)

// Run in its own process via node scripts/test-runtime.cjs --native-policy --filter='Native policy:'.
// The ArkTS store supplies a synthetic profile. No listeners, DNS resolution or outbound traffic are needed.
func TestLexiArkPolicy(t *testing.T) {
	yaml := os.Getenv("LEXI_TEST_POLICY")
	if yaml == "" {
		t.Skip("requires the generated ArkTS fixture")
	}
	setupArkTestGeodata(t)
	raw, err := config.UnmarshalRawConfig([]byte(yaml))
	if err != nil {
		t.Fatal(err)
	}
	raw.GeoXUrl = config.RawGeoXUrl{} // Do not fetch missing databases.
	cfg, err := config.ParseRawConfig(raw)
	if err != nil {
		t.Fatal(err)
	}
	want := []C.RuleType{C.DomainWildcard, C.DstPort, C.IPCIDR, C.DstPort, C.GEOIP, C.AND, C.GEOSITE, C.GEOSITE, C.MATCH}
	if len(cfg.Rules) != len(want) {
		t.Fatalf("got %d rules, want %d", len(cfg.Rules), len(want))
	}
	for i, typ := range want {
		if got := cfg.Rules[i].RuleType(); got != typ {
			t.Fatalf("rule %d: got %v, want %v", i+1, got, typ)
		}
	}
	for _, tc := range []struct {
		host    string
		ip      string
		network C.NetWork
		port    uint16
		index   int
		target  string
	}{
		{"a.demo.test", "", C.TCP, 443, 0, "REJECT-DROP"},
		{"", "192.0.2.2", C.TCP, 8100, 1, "Office"},
		{"", "192.0.2.2", C.TCP, 888, 1, "Office"},
		{"", "2001:db8::1", C.TCP, 443, 2, "Office"},
		{"", "192.0.2.3", C.UDP, 3478, 3, "REJECT"},
		{"", "fd01::1", C.UDP, 443, 4, "DIRECT"},
		{"", "192.168.0.1", C.TCP, 443, 4, "DIRECT"},
		{"", "192.0.2.3", C.UDP, 443, 5, "REJECT"},
		{"www.apple.com", "", C.TCP, 443, 6, "DIRECT"},
		{"www.microsoft.com", "", C.TCP, 443, 7, "DIRECT"},
		{"example.test", "", C.TCP, 443, 8, "DIRECT"},
	} {
		meta := &C.Metadata{Host: tc.host, NetWork: tc.network, DstPort: tc.port}
		if tc.ip != "" {
			meta.DstIP = netip.MustParseAddr(tc.ip)
		}
		found := false
		for i, r := range cfg.Rules {
			if ok, target := r.Match(meta, C.RuleMatchHelper{}); ok {
				found = true
				if i != tc.index || target != tc.target {
					t.Errorf("%+v: matched #%d -> %s", tc, i, target)
				}
				break
			}
		}
		if !found {
			t.Errorf("no rule for %+v", tc)
		}
	}
}

// Match app startup and keep the test process fully offline.
func setupArkTestGeodata(t *testing.T) {
	t.Helper()
	previous := C.Path.HomeDir()
	C.SetHomeDir(t.TempDir())
	t.Cleanup(func() { C.SetHomeDir(previous) })
	for asset, path := range map[string]string{"geosite.dat": C.Path.GeoSite(), "geoip.metadb": C.Path.MMDB()} {
		data, err := os.ReadFile(filepath.Join("../../entry/src/main/resources/rawfile", asset))
		if err != nil {
			t.Fatal(err)
		}
		if err = os.WriteFile(path, data, 0600); err != nil {
			t.Fatal(err)
		}
	}
	if err := geodata.Verify(C.GeositeName); err != nil {
		t.Fatal(err)
	}
}
