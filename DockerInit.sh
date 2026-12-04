#!/bin/sh
set -eu

TARGET_ARCH=${1:-amd64}
TARGET_VARIANT=${2:-}
case "$TARGET_ARCH:$TARGET_VARIANT" in
    amd64:*) KEY=linux-amd64; FILE=xray-linux-amd64 ;;
    arm64:*) KEY=linux-arm64; FILE=xray-linux-arm64 ;;
    arm:*/v7) KEY=linux-armv7; FILE=xray-linux-armv7 ;;
    arm:*/v6) KEY=linux-armv6; FILE=xray-linux-armv6 ;;
    arm:*/v5) KEY=linux-armv5; FILE=xray-linux-armv5 ;;
    arm:*) KEY=linux-armv7; FILE=xray-linux-armv7 ;;
    386:*) KEY=linux-386; FILE=xray-linux-386 ;;
    s390x:*) KEY=linux-s390x; FILE=xray-linux-s390x ;;
    *) echo "Unsupported Docker Xray architecture: $TARGET_ARCH/$TARGET_VARIANT" >&2; exit 1 ;;
esac

mkdir -p build/bin /usr/local/huzf/bin
if [ -f xray-version-list.json ]; then
    cp xray-version-list.json /tmp/xray-version-list.json
else
    curl -fsSL https://raw.githubusercontent.com/Mr-huzhifei/Xray-core/main/xray-version-list.json -o /tmp/xray-version-list.json
fi
VERSION=$(jq -er '.versions | map(select(.current == true))[0].version // .versions[0].version' /tmp/xray-version-list.json)
URL=$(jq -er --arg version "$VERSION" --arg platform "$KEY" '.versions[] | select(.version == $version) | .assets[$platform]' /tmp/xray-version-list.json)
curl -fLsS "$URL" -o /usr/local/huzf/bin/xray
chmod 755 /usr/local/huzf/bin/xray
printf '%s\n' "$VERSION" > /usr/local/huzf/bin/XRAY_VERSION

curl -fLsS https://github.com/Loyalsoldier/v2ray-rules-dat/releases/latest/download/geoip.dat -o build/bin/geoip.dat
curl -fLsS https://github.com/Loyalsoldier/v2ray-rules-dat/releases/latest/download/geosite.dat -o build/bin/geosite.dat
curl -fLsS https://github.com/chocolate4u/Iran-v2ray-rules/releases/latest/download/geoip.dat -o build/bin/geoip_IR.dat
curl -fLsS https://github.com/chocolate4u/Iran-v2ray-rules/releases/latest/download/geosite.dat -o build/bin/geosite_IR.dat
curl -fLsS https://github.com/runetfreedom/russia-v2ray-rules-dat/releases/latest/download/geoip.dat -o build/bin/geoip_RU.dat
curl -fLsS https://github.com/runetfreedom/russia-v2ray-rules-dat/releases/latest/download/geosite.dat -o build/bin/geosite_RU.dat
cp /usr/local/huzf/bin/xray "build/bin/$FILE"
