package middleware

import (
	"net/http/httptest"
	"testing"

	"github.com/gin-gonic/gin"
)

func TestRedirectMiddlewareKeepsQueryAndMatchesPathBoundary(t *testing.T) {
	gin.SetMode(gin.TestMode)
	router := gin.New()
	router.Use(RedirectMiddleware("/"))
	router.GET("/xui/:rest", func(c *gin.Context) { c.Status(204) })
	router.GET("/xuiish", func(c *gin.Context) { c.Status(204) })

	request := httptest.NewRequest("GET", "/xui/user?token=a%2Fb", nil)
	response := httptest.NewRecorder()
	router.ServeHTTP(response, request)
	if response.Code != 301 || response.Header().Get("Location") != "/panel/user?token=a%2Fb" {
		t.Fatalf("redirect = (%d, %q), want (301, %q)", response.Code, response.Header().Get("Location"), "/panel/user?token=a%2Fb")
	}

	request = httptest.NewRequest("GET", "/xuiish", nil)
	response = httptest.NewRecorder()
	router.ServeHTTP(response, request)
	if response.Code != 204 {
		t.Fatalf("prefix collision status = %d, want 204", response.Code)
	}
}
