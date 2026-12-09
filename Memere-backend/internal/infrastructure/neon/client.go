// Package neon reads a project's usage numbers from the Neon management API.
// It is only used by the admin usage page, and only when an API key is set.
package neon

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"time"
)

const defaultBaseURL = "https://console.neon.tech/api/v2"

// ProjectUsage is the project's use in the current billing period. Fields are
// pointers because Neon does not report every field on every plan.
type ProjectUsage struct {
	Name                   string     `json:"name"`
	RegionID               string     `json:"region_id"`
	SyntheticStorageBytes  *int64     `json:"synthetic_storage_size"`
	ComputeTimeSeconds     *int64     `json:"compute_time_seconds"`
	ActiveTimeSeconds      *int64     `json:"active_time_seconds"`
	DataTransferBytes      *int64     `json:"data_transfer_bytes"`
	WrittenDataBytes       *int64     `json:"written_data_bytes"`
	ConsumptionPeriodStart *time.Time `json:"consumption_period_start"`
	ConsumptionPeriodEnd   *time.Time `json:"consumption_period_end"`
}

// Client calls the Neon API with a bearer key.
type Client struct {
	apiKey  string
	baseURL string
	http    *http.Client
}

// NewClient returns a client, or nil when apiKey is empty.
func NewClient(apiKey string) *Client {
	if apiKey == "" {
		return nil
	}
	return &Client{apiKey: apiKey, baseURL: defaultBaseURL, http: &http.Client{Timeout: 10 * time.Second}}
}

// Project fetches one project's usage.
func (c *Client) Project(ctx context.Context, projectID string) (ProjectUsage, error) {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, c.baseURL+"/projects/"+projectID, nil)
	if err != nil {
		return ProjectUsage{}, err
	}
	req.Header.Set("Authorization", "Bearer "+c.apiKey)
	req.Header.Set("Accept", "application/json")
	res, err := c.http.Do(req)
	if err != nil {
		return ProjectUsage{}, fmt.Errorf("neon: %w", err)
	}
	defer res.Body.Close()
	if res.StatusCode != http.StatusOK {
		return ProjectUsage{}, fmt.Errorf("neon: project lookup returned %d", res.StatusCode)
	}
	var body struct {
		Project ProjectUsage `json:"project"`
	}
	if err := json.NewDecoder(res.Body).Decode(&body); err != nil {
		return ProjectUsage{}, fmt.Errorf("neon: decode: %w", err)
	}
	return body.Project, nil
}
