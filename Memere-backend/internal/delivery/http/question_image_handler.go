package http

import (
	"bytes"
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"io"
	"net/http"
	"regexp"
	"strings"

	"github.com/gin-gonic/gin"

	"github.com/Bereke1t2/Memere/memere-backend/internal/domain/service"
	"github.com/Bereke1t2/Memere/memere-backend/pkg/apperror"
)

// maxQuestionImageBytes caps one question figure.
const maxQuestionImageBytes = 5 * 1024 * 1024

// questionImageName is the served name of a figure: the hex SHA-256 of its bytes.
var questionImageName = regexp.MustCompile(`^[0-9a-f]{64}$`)

// QuestionImageHandler stores and serves the figures that questions refer to.
//
// Figures are content-addressed: the object key is the SHA-256 of the bytes. The
// same picture uploaded twice (an exam imported again, a figure shared by two
// questions) lands on the same key and the same URL, so nothing is stored twice
// and a re-upload never breaks a URL already saved on a question.
type QuestionImageHandler struct {
	store     service.ObjectStore
	publicURL string
}

// NewQuestionImageHandler builds a QuestionImageHandler. A nil store disables
// uploads; the serve endpoint then answers 404.
func NewQuestionImageHandler(store service.ObjectStore, publicURL string) *QuestionImageHandler {
	return &QuestionImageHandler{store: store, publicURL: publicURL}
}

func questionImageKey(name string) string { return "question-images/" + name }

// QuestionImageResponse is the body of POST /question-images.
type QuestionImageResponse struct {
	URL string `json:"url"`
}

// Upload handles POST /question-images (teacher/admin). The image is sent as
// multipart/form-data under "file". The response carries the absolute URL to put
// in a question's image_url.
func (h *QuestionImageHandler) Upload(c *gin.Context) {
	if h.store == nil {
		respondError(c, apperror.New(http.StatusServiceUnavailable, "STORAGE_UNAVAILABLE", "object storage is not configured", nil))
		return
	}
	file, _, err := c.Request.FormFile("file")
	if err != nil {
		respondError(c, apperror.BadRequest("missing 'file' form field", err))
		return
	}
	defer file.Close()

	// Read with a +1 guard so a lying Content-Length can't slip past the cap.
	data, err := io.ReadAll(io.LimitReader(file, maxQuestionImageBytes+1))
	if err != nil {
		respondError(c, apperror.Internal(err))
		return
	}
	if len(data) > maxQuestionImageBytes {
		respondError(c, apperror.BadRequest("image exceeds the maximum 5MB limit", nil))
		return
	}
	// Sniff the real type from the bytes; never trust the declared type.
	contentType := http.DetectContentType(data)
	if !strings.HasPrefix(contentType, "image/") {
		respondError(c, apperror.BadRequest("uploaded file is not an image", nil))
		return
	}

	sum := sha256.Sum256(data)
	name := hex.EncodeToString(sum[:])
	ctx := c.Request.Context()
	key := questionImageKey(name)

	exists, err := h.store.Exists(ctx, key)
	if err != nil {
		respondError(c, apperror.Internal(err))
		return
	}
	if !exists {
		if err := h.store.Put(ctx, key, contentType, bytes.NewReader(data)); err != nil {
			respondError(c, apperror.Internal(err))
			return
		}
	}

	resp := QuestionImageResponse{
		URL: fmt.Sprintf("%s/api/v1/question-images/%s", strings.TrimRight(h.publicURL, "/"), name),
	}
	respondJSON(c, http.StatusOK, &resp)
}

// Serve handles GET /question-images/:name (public). The bytes never change for
// a name, so they are served with a long, immutable cache lifetime. They are
// streamed through the backend so the Google Drive backend is never exposed.
func (h *QuestionImageHandler) Serve(c *gin.Context) {
	name := c.Param("name")
	if h.store == nil || !questionImageName.MatchString(name) {
		respondError(c, apperror.NotFound("image not found", nil))
		return
	}
	rc, err := h.store.Get(c.Request.Context(), questionImageKey(name))
	if err != nil {
		respondError(c, apperror.NotFound("image not found", nil))
		return
	}
	defer rc.Close()

	data, err := io.ReadAll(io.LimitReader(rc, maxQuestionImageBytes+1))
	if err != nil {
		respondError(c, apperror.Internal(err))
		return
	}
	c.Header("Cache-Control", "public, max-age=31536000, immutable")
	c.Data(http.StatusOK, http.DetectContentType(data), data)
}
