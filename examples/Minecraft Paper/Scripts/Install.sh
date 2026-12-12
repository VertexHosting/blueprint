#!/bin/bash
set -euo pipefail

data=/opt/minecraft-paper
[[ "$PAPER_SHA256" =~ ^[0-9a-f]{64}$ ]] || { echo "Invalid Paper SHA-256 checksum" >&2; exit 1; }
case "$PAPER_URL" in
    "https://fill-data.papermc.io/v1/objects/$PAPER_SHA256/"*.jar) ;;
    *) echo "Use a pinned PaperMC download URL matching PAPER_SHA256" >&2; exit 1 ;;
esac
[[ ! -L "$data" ]] || { echo "Refusing a symlinked data directory" >&2; exit 1; }
if [[ "$ACCEPT_EULA" != true && ! -d "$data" ]]; then
    echo "Review https://www.minecraft.net/eula before accepting" >&2
    exit 1
fi

export DEBIAN_FRONTEND=noninteractive
if ! command -v curl >/dev/null || ! /usr/bin/java -version 2>&1 | grep -Eq 'version "21([."]|$)'; then
    apt-get update
    apt-get install -y --no-install-recommends ca-certificates curl openjdk-21-jre-headless
fi

getent group minecraft >/dev/null || groupadd --system minecraft
id minecraft >/dev/null 2>&1 || useradd --system --gid minecraft --home-dir "$data" --shell /usr/sbin/nologin minecraft
[[ $(id -u minecraft) != 0 && $(getent group minecraft | cut -d: -f3) != 0 ]]
install -d -o minecraft -g minecraft -m 0750 "$data"
chown -hR minecraft:minecraft "$data"
# Reinstalls touch guest-writable files only after dropping privileges.
defaults=$(mktemp /run/vnode-paper.XXXXXXXX)
trap 'rm -f -- "$defaults"' EXIT
install -m 0644 "$VNODE_ASSET_DIR/Configuration/Server.properties" "$defaults"
runuser -u minecraft -g minecraft -- /bin/bash -s -- "$data" "$ACCEPT_EULA" "$PAPER_URL" "$PAPER_SHA256" "$defaults" <<'PAPER'
set -euo pipefail
data=$1
ACCEPT_EULA=$2
PAPER_URL=$3
PAPER_SHA256=$4
eula=$data/eula.txt
if ! grep -Fxq 'eula=true' "$eula" 2>/dev/null && [[ "$ACCEPT_EULA" != true ]]; then
    echo "Review https://www.minecraft.net/eula and resolve the blueprint with ACCEPT_EULA=true" >&2
    exit 1
fi

if ! grep -Fxq 'eula=true' "$eula" 2>/dev/null; then
    printf 'eula=true\n' > "$eula"
fi
if [[ ! -e "$data/server.properties" ]]; then
    install -m 0644 "$5" "$data/server.properties"
fi

if printf '%s  %s\n' "$PAPER_SHA256" "$data/Server.jar" | sha256sum --check --status; then
    echo "The pinned Paper build is already installed"
    exit 0
fi
jar=$(mktemp "$data/.Paper.XXXXXXXX")
trap 'rm -f -- "$jar"' EXIT
curl --fail --silent --show-error --location --proto '=https' --proto-redir '=https' \
     --connect-timeout 10 --max-time 180 --max-filesize 157286400 --retry 2 --output "$jar" "$PAPER_URL"
printf '%s  %s\n' "$PAPER_SHA256" "$jar" | sha256sum --check --status
mv -f -- "$jar" "$data/Server.jar"
echo "Installed the pinned Paper build"
PAPER
