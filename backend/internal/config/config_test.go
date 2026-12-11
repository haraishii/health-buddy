package config

import (
	"testing"
	"time"
)

// requiredEnv sets what Load needs and clears optional settings a developer may have exported.
func requiredEnv(t *testing.T) {
	t.Setenv("DATABASE_URL", "postgres://x")
	t.Setenv("JWT_SECRET", "0123456789abcdef0123456789abcdef")
	for _, k := range []string{"OLLAMA_VISION_MODEL", "OLLAMA_VISION_TIMEOUT", "PHOTO_DAILY_LIMIT"} {
		t.Setenv(k, "")
	}
}

func TestLoadPhotoDailyLimit(t *testing.T) {
	requiredEnv(t)
	if c, err := Load(); err != nil || c.PhotoDailyLimit != 0 {
		t.Fatalf("default limit = %d, err = %v; want 0 (no limit)", c.PhotoDailyLimit, err)
	}
	t.Setenv("PHOTO_DAILY_LIMIT", "20")
	if c, err := Load(); err != nil || c.PhotoDailyLimit != 20 {
		t.Fatalf("limit = %d, err = %v; want 20", c.PhotoDailyLimit, err)
	}
	for _, bad := range []string{"-1", "x"} {
		t.Setenv("PHOTO_DAILY_LIMIT", bad)
		if _, err := Load(); err == nil || err.Error() != "PHOTO_DAILY_LIMIT must be a whole number, 0 for no limit" {
			t.Fatalf("%q: err = %v", bad, err)
		}
	}
}

func TestLoadVisionDefaults(t *testing.T) {
	requiredEnv(t)
	c, err := Load()
	if err != nil {
		t.Fatal(err)
	}
	if c.OllamaVisionModel != "gemma4:31b" || c.OllamaVisionTimeout != 30*time.Second {
		t.Fatalf("vision model %q timeout %s, want gemma4:31b and 30s", c.OllamaVisionModel, c.OllamaVisionTimeout)
	}
}

func TestLoadVisionTimeoutInvalid(t *testing.T) {
	requiredEnv(t)
	t.Setenv("OLLAMA_VISION_TIMEOUT", "abc")
	if _, err := Load(); err == nil || err.Error() != "OLLAMA_VISION_TIMEOUT must be a duration such as 30s" {
		t.Fatalf("err = %v", err)
	}
}
