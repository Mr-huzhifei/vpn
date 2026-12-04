package service

import (
	"encoding/json"
	"fmt"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strconv"
	"strings"
	"syscall"
	"time"

	"github.com/mhsanaei/3x-ui/v2/config"
	"github.com/mhsanaei/3x-ui/v2/logger"
)

// PanelService provides business logic for panel management operations.
// It handles panel restart, updates, and system-level panel controls.
type PanelService struct{}

// PanelUpdateInfo contains the current and latest available panel versions.
type PanelUpdateInfo struct {
	CurrentVersion  string `json:"currentVersion"`
	LatestVersion   string `json:"latestVersion"`
	DownloadURL     string `json:"downloadUrl"`
	UpdateAvailable bool   `json:"updateAvailable"`
}

type panelVersionManifest struct {
	Version string            `json:"version"`
	Assets  map[string]string `json:"assets"`
}

const panelVersionManifestURL = "https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/version.json"

func (s *PanelService) RestartPanel(delay time.Duration) error {
	p, err := os.FindProcess(syscall.Getpid())
	if err != nil {
		return err
	}
	go func() {
		time.Sleep(delay)
		err := p.Signal(syscall.SIGHUP)
		if err != nil {
			logger.Error("failed to send SIGHUP signal:", err)
		}
	}()
	return nil
}

// GetUpdateInfo checks GitHub for the latest huzf release.
func (s *PanelService) GetUpdateInfo() (*PanelUpdateInfo, error) {
	manifest, err := fetchPanelVersionManifest()
	if err != nil {
		return nil, err
	}
	latest := manifest.Version
	assetURL := manifest.Assets[panelPlatformKey()]
	if assetURL == "" {
		return nil, fmt.Errorf("panel version manifest has no asset for %s", panelPlatformKey())
	}
	current := config.GetVersion()
	return &PanelUpdateInfo{
		CurrentVersion:  current,
		LatestVersion:   latest,
		DownloadURL:     assetURL,
		UpdateAvailable: isNewerVersion(latest, current),
	}, nil
}

// StartUpdate starts the official updater outside of the current web request.
func (s *PanelService) StartUpdate() error {
	if runtime.GOOS != "linux" {
		return fmt.Errorf("panel web update is supported only on Linux installations")
	}

	curl, err := exec.LookPath("curl")
	if err != nil {
		return fmt.Errorf("curl is required to download the panel package: %w", err)
	}
	info, err := s.GetUpdateInfo()
	if err != nil {
		return err
	}
	if !info.UpdateAvailable {
		return fmt.Errorf("panel is already up to date")
	}

	mainFolder := resolveUpdateFolders()
	updateScript := `set -euo pipefail
curl_bin=$1; asset_url=$2; install_dir=$3; version=$4
package=$(mktemp); stage=$(mktemp -d); backup=""; stopped=0; completed=0
cleanup() {
  status=$?
  rm -f "$package" "$install_dir/huzf.new" "$install_dir/huzf.sh.new" "$install_dir/VERSION.new" /usr/bin/huzf.new
  if [ "$completed" -ne 1 ] && [ "$stopped" -eq 1 ]; then
    cp -a "$backup/." "$install_dir/" 2>/dev/null || true
    if [ -f "$backup/command" ]; then cp -p "$backup/command" /usr/bin/huzf 2>/dev/null || true; fi
    if command -v systemctl >/dev/null 2>&1; then systemctl start huzf || true; else rc-service huzf start || true; fi
  fi
  rm -rf "$stage" "$backup"
  exit "$status"
}
trap cleanup EXIT
"$curl_bin" -fLsS "$asset_url" -o "$package"
tar -xzf "$package" -C "$stage"
[ -x "$stage/huzf/huzf" ] && [ -f "$stage/huzf/huzf.sh" ] || { echo "Release archive is missing huzf files" >&2; exit 1; }
mkdir -p "$install_dir"
backup=$(mktemp -d)
cp -a "$install_dir/." "$backup/"
[ ! -f /usr/bin/huzf ] || cp -p /usr/bin/huzf "$backup/command"
cp "$stage/huzf/huzf" "$install_dir/huzf.new"
cp "$stage/huzf/huzf.sh" "$install_dir/huzf.sh.new"
cp "$stage/huzf/huzf.sh" /usr/bin/huzf.new
printf '%s\n' "$version" > "$install_dir/VERSION.new"
chmod +x "$install_dir/huzf.new" "$install_dir/huzf.sh.new" /usr/bin/huzf.new
if command -v systemctl >/dev/null 2>&1; then systemctl stop huzf || true; else rc-service huzf stop || true; fi
stopped=1
mv -f "$install_dir/huzf.new" "$install_dir/huzf"
mv -f "$install_dir/huzf.sh.new" "$install_dir/huzf.sh"
mv -f /usr/bin/huzf.new /usr/bin/huzf
mv -f "$install_dir/VERSION.new" "$install_dir/VERSION"
if command -v systemctl >/dev/null 2>&1; then systemctl start huzf; else rc-service huzf start; fi
completed=1`

	if systemdRun, err := exec.LookPath("systemd-run"); err == nil {
		unitName := fmt.Sprintf("huzf-web-update-%d", time.Now().Unix())
		cmd := exec.Command(systemdRun, "--unit", unitName, "/bin/bash", "-c", updateScript, "huzf-update", curl, info.DownloadURL, mainFolder, info.LatestVersion)
		out, err := cmd.CombinedOutput()
		if err == nil {
			logger.Infof("started panel update job via systemd-run unit %s", unitName)
			return nil
		}
		output := strings.TrimSpace(string(out))
		if !strings.Contains(output, "System has not been booted with systemd") && !strings.Contains(output, "Failed to connect to bus") {
			return fmt.Errorf("failed to start panel update job: %w: %s", err, output)
		}
	}

	cmd := exec.Command("/bin/bash", "-c", updateScript, "huzf-update", curl, info.DownloadURL, mainFolder, info.LatestVersion)
	setDetachedProcess(cmd)
	if err := cmd.Start(); err != nil {
		return fmt.Errorf("failed to start panel update job: %w", err)
	}
	if err := cmd.Process.Release(); err != nil {
		logger.Warning("failed to release panel update process:", err)
	}
	logger.Infof("started panel update job with pid %d", cmd.Process.Pid)
	return nil
}

func fetchPanelVersionManifest() (*panelVersionManifest, error) {
	client := &http.Client{Timeout: 10 * time.Second}
	resp, err := client.Get(panelVersionManifestURL)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("panel version manifest returned status %d: %s", resp.StatusCode, resp.Status)
	}

	var manifest panelVersionManifest
	if err := json.NewDecoder(resp.Body).Decode(&manifest); err != nil {
		return nil, err
	}
	manifest.Version = normalizeVersionTag(manifest.Version)
	if _, ok := parseVersionParts(manifest.Version); !ok {
		return nil, fmt.Errorf("panel version manifest has invalid version %q", manifest.Version)
	}
	if len(manifest.Assets) == 0 {
		return nil, fmt.Errorf("panel version manifest contains no platform assets")
	}
	return &manifest, nil
}

func panelPlatformKey() string {
	arch := runtime.GOARCH
	if runtime.GOOS == "linux" {
		if machine, err := exec.Command("uname", "-m").Output(); err == nil {
			switch strings.TrimSpace(string(machine)) {
			case "armv5l":
				arch = "armv5"
			case "armv6l":
				arch = "armv6"
			case "armv7l":
				arch = "armv7"
			}
		}
	}
	if runtime.GOOS == "windows" {
		return runtime.GOOS + "-" + arch
	}
	switch arch {
	case "arm":
		if os.Getenv("GOARM") == "5" {
			arch = "armv5"
		} else if os.Getenv("GOARM") == "6" {
			arch = "armv6"
		} else {
			arch = "armv7"
		}
	}
	return runtime.GOOS + "-" + arch
}

func resolveUpdateFolders() string {
	mainFolder := os.Getenv("XUI_MAIN_FOLDER")
	if mainFolder == "" {
		if exePath, err := os.Executable(); err == nil {
			mainFolder = filepath.Dir(exePath)
		}
	}
	if mainFolder == "" {
		mainFolder = "/usr/local/huzf"
	}
	return mainFolder
}

func isNewerVersion(latest string, current string) bool {
	cmp, ok := compareVersionStrings(latest, current)
	if !ok {
		return normalizeVersionTag(latest) != normalizeVersionTag(current)
	}
	return cmp > 0
}

func compareVersionStrings(a string, b string) (int, bool) {
	aParts, okA := parseVersionParts(a)
	bParts, okB := parseVersionParts(b)
	if !okA || !okB {
		return 0, false
	}
	for i := 0; i < len(aParts); i++ {
		if aParts[i] > bParts[i] {
			return 1, true
		}
		if aParts[i] < bParts[i] {
			return -1, true
		}
	}
	return 0, true
}

func parseVersionParts(version string) ([3]int, bool) {
	var result [3]int
	parts := strings.Split(normalizeVersionTag(version), ".")
	if len(parts) != 3 {
		return result, false
	}
	for i, part := range parts {
		n, err := strconv.Atoi(part)
		if err != nil {
			return result, false
		}
		result[i] = n
	}
	return result, true
}

func normalizeVersionTag(version string) string {
	return strings.TrimPrefix(strings.TrimSpace(version), "v")
}

func shellQuote(value string) string {
	return "'" + strings.ReplaceAll(value, "'", "'\\''") + "'"
}
