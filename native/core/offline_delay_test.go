package main

import (
	"encoding/json"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"strconv"
	"sync/atomic"
	"testing"
	"time"
)

func TestOfflineDelayUsesProxyWithoutVPN(t *testing.T) {
	var attempts, tunneled, reached atomic.Int32
	target := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { reached.Add(1); w.WriteHeader(204) }))
	defer target.Close()
	proxy := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != "CONNECT" || r.Host != target.Listener.Addr().String() {
			t.Errorf("unexpected probe: %s %s", r.Method, r.Host)
			w.WriteHeader(400)
			return
		}
		if attempts.Add(1) == 1 {
			w.WriteHeader(http.StatusBadGateway)
			return
		}
		upstream, err := net.Dial("tcp", r.Host)
		if err != nil {
			w.WriteHeader(502)
			return
		}
		client, _, err := w.(http.Hijacker).Hijack()
		if err != nil {
			upstream.Close()
			return
		}
		tunneled.Add(1)
		fmt.Fprint(client, "HTTP/1.1 200 Connection Established\r\n\r\n")
		go func() { defer upstream.Close(); defer client.Close(); io.Copy(upstream, client) }()
		io.Copy(client, upstream)
	}))
	defer proxy.Close()
	host, port, _ := net.SplitHostPort(proxy.Listener.Addr().String())
	number, _ := strconv.Atoi(port)
	profile := []byte(fmt.Sprintf("proxies:\n - {name: probe, type: http, server: %s, port: %d}\n", host, number))
	var result offlineDelayResult
	if err := json.Unmarshal([]byte(offlineDelayJSONAt(profile, "probe", target.URL)), &result); err != nil {
		t.Fatal(err)
	}
	if result.Error != "" || attempts.Load() != 2 || tunneled.Load() != 1 || reached.Load() != 1 || result.Delay == 0 {
		t.Fatalf("single retry: %+v attempts=%d tunnels=%d reached=%d", result, attempts.Load(), tunneled.Load(), reached.Load())
	}

	id := startDelayJobAt(profile, `["probe","probe"]`, target.URL)
	defer cancelDelayJob(id)
	var results []delayJobResult
	deadline := time.Now().Add(3 * time.Second)
	for {
		var snapshot delayJobSnapshot
		if err := json.Unmarshal([]byte(pollDelayJob(id)), &snapshot); err != nil {
			t.Fatal(err)
		}
		results = append(results, snapshot.Results...)
		if snapshot.Done {
			break
		}
		if time.Now().After(deadline) {
			t.Fatal("local batch did not complete")
		}
		time.Sleep(time.Millisecond)
	}
	if len(results) != 1 || results[0].Name != "probe" || results[0].Delay == 0 || reached.Load() != 2 || tunneled.Load() != 2 {
		t.Fatalf("batch did not reach the selected target through the proxy exactly once: %+v", results)
	}
	proxy.Close()
	result = testProfileDelay(profile, "probe", target.URL, 100*time.Millisecond)
	if result.Error == "" || result.Delay != 0 {
		t.Fatalf("unavailable proxy produced success: %+v", result)
	}
	if reached.Load() != 2 {
		t.Fatal("failed proxy silently fell back to direct")
	}
}

func TestOfflineDelayVlessRealitySubscription(t *testing.T) {
	const uri = "vless://00000000-0000-4000-8000-000000000001@node.example.com:443?security=reality&pbk=AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA&sid=0123456789abcdef"
	for _, flag := range []string{"true", "false", ""} {
		link := uri
		if flag != "" {
			link += "&support-x25519mlkem768=" + flag
		}
		raw, err := decodeProfile([]byte(link + "#RealityTest"))
		if err != nil || len(raw.Proxy) != 1 {
			t.Fatalf("failed to decode link: %v", err)
		}
		opts, _ := raw.Proxy[0]["reality-opts"].(map[string]any)
		value, present := opts["support-x25519mlkem768"]
		if present != (flag != "") || (present && value != (flag == "true")) {
			t.Errorf("flag %q became %#v (present=%t)", flag, value, present)
		}
	}
}
