package cf

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync/atomic"
	"testing"

	cf "github.com/cloudflare/cloudflare-go"
	"github.com/crowdsecurity/crowdsec-cloudflare-worker-bouncer/pkg/cfg"
	"gopkg.in/yaml.v3"
)

type routeAPI struct {
	mockCFAPI
	client *cf.API
}

func (a routeAPI) UploadWorker(context.Context, *cf.ResourceContainer, cf.CreateWorkerParams) (cf.WorkerScriptResponse, error) {
	var resp cf.WorkerScriptResponse
	resp.ID = "test-worker"
	return resp, nil
}

func (a routeAPI) CreateWorkerRoute(ctx context.Context, zone *cf.ResourceContainer, params cf.CreateWorkerRouteParams) (cf.WorkerRouteResponse, error) {
	return a.client.CreateWorkerRoute(ctx, zone, params)
}

func TestRouteFailureMode(t *testing.T) {
	for _, tc := range []struct {
		name, setting string
		want, applied any
		wantErr       string
	}{
		{"default", "", nil, false, ""},
		{"disabled", "fail_open: false", false, false, ""},
		{"enabled", "fail_open: true", true, true, ""},
		{"ignored", "fail_open: true", true, false, "fail_open=true"},
		{"unconfirmed", "fail_open: false", false, nil, "fail_open=false"},
		{"rejected", "fail_open: true", true, nil, "route denied"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			var zone cfg.ZoneConfig
			if err := yaml.Unmarshal([]byte("zone_id: test-zone\nroutes_to_protect: ['example.com/*']\n"+tc.setting), &zone); err != nil {
				t.Fatal(err)
			}
			var calls atomic.Int32
			server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				calls.Add(1)
				if r.Method != "POST" || r.URL.Path != "/zones/test-zone/workers/routes" {
					t.Errorf("unexpected request: %s %s", r.Method, r.URL.Path)
				}
				var body map[string]any
				if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
					t.Error(err)
				}
				mode, present := body["request_limit_fail_open"]
				if body["pattern"] != "example.com/*" || body["script"] != "test-worker" || mode != tc.want || present != (tc.want != nil) {
					t.Errorf("unexpected route: %v", body)
				}
				if tc.name == "rejected" {
					http.Error(w, `{"success":false,"errors":[{"code":10000,"message":"route denied"}]}`, http.StatusForbidden)
					return
				}
				json.NewEncoder(w).Encode(map[string]any{
					"success": true,
					"result":  map[string]any{"id": "route", "request_limit_fail_open": tc.applied},
				})
			}))
			defer server.Close()

			client, err := cf.NewWithAPIToken("test", cf.BaseURL(server.URL))
			if err != nil {
				t.Fatal(err)
			}
			m := newTestManager()
			m.AccountCfg.ZoneConfigs = []*cfg.ZoneConfig{&zone}
			m.api = &routeAPI{client: client}
			err = m.DeployInfra()
			if calls.Load() != 1 {
				t.Fatalf("got %d route requests, want 1", calls.Load())
			}
			if tc.wantErr != "" {
				if err == nil || !strings.Contains(err.Error(), tc.wantErr) {
					t.Fatalf("expected %q, got %v", tc.wantErr, err)
				}
			} else if err != nil {
				t.Fatal(err)
			}
		})
	}
}
