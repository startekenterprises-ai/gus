#!/bin/sh
# GUS for Linux (alpha) — companion install + systemd user service.
# Web GUS prompts this download so GUS can control this machine
# through PC Shield. Screenshot needs scrot/gnome-screenshot/grim;
# click/type need xdotool (X11) or ydotool (Wayland); admin uses pkexec.
set -eu
REPO="${GUS_REPO:-$(cd "$(dirname "$0")/../.." && pwd)}"
[ -f "$REPO/hosts/pc-companion/gus-pc.mjs" ] || { echo "GUS repo not found at $REPO"; exit 1; }
command -v node >/dev/null || { echo "Node.js 22+ required"; exit 1; }
(cd "$REPO" && npm install && npm run build)
mkdir -p "$HOME/.local/bin" "$HOME/.config/systemd/user"
printf '#!/bin/sh\nexec node "%s/hosts/pc-companion/gus-pc.mjs" "$@"\n' "$REPO" > "$HOME/.local/bin/gus"
chmod +x "$HOME/.local/bin/gus"
sed "s|__REPO__|$REPO|g" "$REPO/hosts/linux-app/gus-pc.service" > "$HOME/.config/systemd/user/gus-pc.service"
systemctl --user daemon-reload || true
echo "Installed. Try: gus status   (Shield starts Standard)"
echo "Serve cloud queue: systemctl --user enable --now gus-pc"
