// Package config reads settings from environment variables.
package config

import (
	"errors"
	"os"
	"strconv"
	"time"
)

type Config struct {
	Port        string
	DatabaseURL string
	JWTSecret   string
	TokenTTL    time.Duration
	CORSOrigin  string

	// AllowDraftLabelRules makes the API use food label rules that a nutritionist has not approved yet.
	// Only for local testing with the dummy rules.
	AllowDraftLabelRules bool

	// AI Coach model on Ollama. Off (rule-based answers only) unless OLLAMA_API_KEY or OLLAMA_BASE_URL is set.
	OllamaEnabled bool
	OllamaBaseURL string // https://ollama.com (Ollama Cloud) or http://localhost:11434 (local, no key)
	OllamaAPIKey  string // from ollama.com/settings/keys; never put it in the app
	OllamaModel   string
	OllamaTimeout time.Duration // past this the coach answers from its rules instead

	// Scan Meal photos: a vision model on the same Ollama account. gemma4:31b is the one in the free plan.
	OllamaVisionModel   string
	OllamaVisionTimeout time.Duration

	// PhotoDailyLimit caps Scan Meal photo analyses per user per day; 0 means no limit.
	PhotoDailyLimit int
}

func Load() (Config, error) {
	c := Config{
		Port:        getenv("PORT", "8080"),
		DatabaseURL: os.Getenv("DATABASE_URL"),
		JWTSecret:   os.Getenv("JWT_SECRET"),
		CORSOrigin:  getenv("CORS_ORIGIN", "*"),
	}
	if c.DatabaseURL == "" {
		return c, errors.New("DATABASE_URL is required")
	}
	if len(c.JWTSecret) < 32 {
		return c, errors.New("JWT_SECRET must be at least 32 characters")
	}

	ttl, err := time.ParseDuration(getenv("TOKEN_TTL", "72h"))
	if err != nil {
		return c, errors.New("TOKEN_TTL must be a duration such as 72h")
	}
	c.TokenTTL = ttl

	c.AllowDraftLabelRules, _ = strconv.ParseBool(os.Getenv("ALLOW_DRAFT_LABEL_RULES"))

	c.OllamaAPIKey = os.Getenv("OLLAMA_API_KEY")
	c.OllamaEnabled = c.OllamaAPIKey != "" || os.Getenv("OLLAMA_BASE_URL") != ""
	c.OllamaBaseURL = getenv("OLLAMA_BASE_URL", "https://ollama.com")
	c.OllamaModel = getenv("OLLAMA_MODEL", "gpt-oss:120b")
	// The app gives up after 20 s, so the model must answer well before that.
	if c.OllamaTimeout, err = time.ParseDuration(getenv("OLLAMA_TIMEOUT", "12s")); err != nil || c.OllamaTimeout <= 0 {
		return c, errors.New("OLLAMA_TIMEOUT must be a duration such as 12s")
	}
	c.OllamaVisionModel = getenv("OLLAMA_VISION_MODEL", "gemma4:31b")
	if c.OllamaVisionTimeout, err = time.ParseDuration(getenv("OLLAMA_VISION_TIMEOUT", "30s")); err != nil ||
		c.OllamaVisionTimeout <= 0 {
		return c, errors.New("OLLAMA_VISION_TIMEOUT must be a duration such as 30s")
	}
	if v := os.Getenv("PHOTO_DAILY_LIMIT"); v != "" {
		if c.PhotoDailyLimit, err = strconv.Atoi(v); err != nil || c.PhotoDailyLimit < 0 {
			return c, errors.New("PHOTO_DAILY_LIMIT must be a whole number, 0 for no limit")
		}
	}
	return c, nil
}

func getenv(key, fallback string) string {
	if v := os.Getenv(key); v != "" {
		return v
	}
	return fallback
}
