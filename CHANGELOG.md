# Changelog

All notable changes to this project are documented here. Versions follow Semantic Versioning.

## [v1.0.0] - 2026-12-04

### Changed
- Rebranded the login page and panel identity to huzf.
- Set the panel release version to 1.0.0 and made version labels read the running panel version.
- Pointed panel release/install links to `Mr-huzhifei/vpn`.
- Added independent panel `version.json` and Xray `xray-version-list.json` channels, both initialized at `v1.0.0`.
- Panel updates now follow the panel manifest only; kernel switches follow the Xray manifest only. The two release trains do not share versions.
- Rewrote the English README for this project and documented the tag-based release model.
- Renamed the Linux management command, executable and service to `huzf` (`huzf start` replaces `x-ui start`).
- Renamed service assets and package artifacts to use the `huzf` brand and removed upstream author references from scripts.
- Added an independent `huzf-Xray` release pipeline that republishes kernel binaries to the new repository.

### Fixed
- Resolved the panel version request against the configured web base path.
- Bound the update tag on the home card to the panel update dialog.
- Cleared staticcheck findings in the version manifest code.

### Preserved
- Backend authentication and panel logic.
- Application and Xray logging behavior.
- Database schema, node management and existing `/etc/x-ui` data locations.
