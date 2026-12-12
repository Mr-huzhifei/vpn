package middleware

import (
	"net/http"
	"strings"

	"github.com/gin-gonic/gin"
)

// RedirectMiddleware returns a Gin middleware that handles URL redirections.
// It provides backward compatibility by redirecting old '/xui' paths to new '/panel' paths,
// including API endpoints. The middleware performs permanent redirects (301) for SEO purposes.
func RedirectMiddleware(basePath string) gin.HandlerFunc {
	return func(c *gin.Context) {
		// Redirect from old '/xui' path to '/panel'
		redirects := []struct {
			from string
			to   string
		}{
			{from: "panel/API", to: "panel/api"},
			{from: "xui/API", to: "panel/api"},
			{from: "xui", to: "panel"},
		}

		requestPath := c.Request.URL.Path
		for _, redirect := range redirects {
			from, to := basePath+redirect.from, basePath+redirect.to
			if requestPath != from && !strings.HasPrefix(requestPath, from+"/") {
				continue
			}

			newPath := to + requestPath[len(from):]
			if query := c.Request.URL.RawQuery; query != "" {
				newPath += "?" + query
			}
			c.Redirect(http.StatusMovedPermanently, newPath)
			c.Abort()
			return
		}

		c.Next()
	}
}
