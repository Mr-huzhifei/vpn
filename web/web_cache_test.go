package web

import "testing"

func TestStaticAssetCacheControl(t *testing.T) {
	tests := []struct {
		name         string
		requestURI   string
		assetsPrefix string
		version      string
		want         string
	}{
		{
			name:         "versioned asset",
			requestURI:   "/panel/assets/js/app.js?v1.2.3",
			assetsPrefix: "/panel/assets/",
			version:      "v1.2.3",
			want:         "public, max-age=31536000, immutable",
		},
		{
			name:         "fixed asset URL",
			requestURI:   "/panel/assets/moment/moment.min.js",
			assetsPrefix: "/panel/assets/",
			version:      "v1.2.3",
			want:         "no-cache",
		},
		{
			name:         "unrelated query string",
			requestURI:   "/panel/assets/moment/moment.min.js?locale=fa",
			assetsPrefix: "/panel/assets/",
			version:      "v1.2.3",
			want:         "no-cache",
		},
		{
			name:         "non asset path",
			requestURI:   "/panel/VERSION?v1.2.3",
			assetsPrefix: "/panel/assets/",
			version:      "v1.2.3",
			want:         "",
		},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			if got := staticAssetCacheControl(tt.requestURI, tt.assetsPrefix, tt.version); got != tt.want {
				t.Fatalf("staticAssetCacheControl(%q) = %q, want %q", tt.requestURI, got, tt.want)
			}
		})
	}
}
