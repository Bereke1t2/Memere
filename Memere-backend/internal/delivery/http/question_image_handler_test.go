package http

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"io"
	"mime/multipart"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/gin-gonic/gin"
)

// memStore is an in-memory ObjectStore that counts writes.
type memStore struct {
	mu   sync.Mutex
	objs map[string][]byte
	puts int
}

func (m *memStore) PresignPut(context.Context, string, string, time.Duration) (string, error) {
	return "", nil
}
func (m *memStore) PresignGet(context.Context, string, time.Duration) (string, error) { return "", nil }
func (m *memStore) Put(_ context.Context, key, _ string, body io.Reader) error {
	b, err := io.ReadAll(body)
	if err != nil {
		return err
	}
	m.mu.Lock()
	defer m.mu.Unlock()
	m.objs[key] = b
	m.puts++
	return nil
}
func (m *memStore) Get(_ context.Context, key string) (io.ReadCloser, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	b, ok := m.objs[key]
	if !ok {
		return nil, errors.New("missing")
	}
	return io.NopCloser(bytes.NewReader(b)), nil
}
func (m *memStore) Exists(_ context.Context, key string) (bool, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	_, ok := m.objs[key]
	return ok, nil
}
func (m *memStore) Delete(_ context.Context, key string) error {
	m.mu.Lock()
	defer m.mu.Unlock()
	delete(m.objs, key)
	return nil
}

// A minimal valid PNG header is enough for content sniffing.
var tinyPNG = append([]byte("\x89PNG\r\n\x1a\n"), make([]byte, 64)...)

func uploadImage(t *testing.T, r *gin.Engine, data []byte) *httptest.ResponseRecorder {
	t.Helper()
	var body bytes.Buffer
	w := multipart.NewWriter(&body)
	part, _ := w.CreateFormFile("file", "fig.png")
	_, _ = part.Write(data)
	_ = w.Close()
	req := httptest.NewRequest(http.MethodPost, "/question-images", &body)
	req.Header.Set("Content-Type", w.FormDataContentType())
	rec := httptest.NewRecorder()
	r.ServeHTTP(rec, req)
	return rec
}

func TestQuestionImageUploadIsContentAddressed(t *testing.T) {
	gin.SetMode(gin.TestMode)
	store := &memStore{objs: map[string][]byte{}}
	h := NewQuestionImageHandler(store, "https://api.example.com/")
	r := gin.New()
	r.POST("/question-images", h.Upload)
	r.GET("/question-images/:name", h.Serve)

	first := uploadImage(t, r, tinyPNG)
	if first.Code != http.StatusOK {
		t.Fatalf("upload: %d %s", first.Code, first.Body.String())
	}
	second := uploadImage(t, r, tinyPNG)
	if first.Body.String() != second.Body.String() {
		t.Fatalf("same bytes gave different urls: %s vs %s", first.Body, second.Body)
	}
	if store.puts != 1 {
		t.Fatalf("same image stored %d times", store.puts)
	}

	var resp struct {
		Data QuestionImageResponse `json:"data"`
		QuestionImageResponse
	}
	_ = json.Unmarshal(first.Body.Bytes(), &resp)
	url := resp.Data.URL
	if url == "" {
		url = resp.URL
	}
	const prefix = "https://api.example.com/api/v1/question-images/"
	if !strings.HasPrefix(url, prefix) {
		t.Fatalf("unexpected url %q", url)
	}

	get := httptest.NewRecorder()
	r.ServeHTTP(get, httptest.NewRequest(http.MethodGet, "/question-images/"+strings.TrimPrefix(url, prefix), nil))
	if get.Code != http.StatusOK || !bytes.Equal(get.Body.Bytes(), tinyPNG) {
		t.Fatalf("serve: %d", get.Code)
	}
}

func TestQuestionImageRejectsNonImagesAndBadNames(t *testing.T) {
	gin.SetMode(gin.TestMode)
	store := &memStore{objs: map[string][]byte{}}
	h := NewQuestionImageHandler(store, "https://api.example.com")
	r := gin.New()
	r.POST("/question-images", h.Upload)
	r.GET("/question-images/:name", h.Serve)

	if rec := uploadImage(t, r, []byte("<html>not an image</html>")); rec.Code != http.StatusBadRequest {
		t.Fatalf("non-image accepted: %d", rec.Code)
	}
	rec := httptest.NewRecorder()
	r.ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/question-images/..%2Fcourses", nil))
	if rec.Code != http.StatusNotFound {
		t.Fatalf("bad name served: %d", rec.Code)
	}
}
