
#!/bin/bash
set -Eeuo pipefail

BASE="$HOME/alpine"
ROOTFS="$BASE/rootfs"
ALPINE_VERSION="3.24.4"
ARCH="$(uname -m)"

if [[ "$ARCH" != "x86_64" ]]; then
    echo "This installer currently supports x86_64 only."
    exit 1
fi

for cmd in wget tar chmod mkdir; do
    command -v "$cmd" >/dev/null 2>&1 || {
        echo "Missing host command: $cmd"
        exit 1
    }
done

mkdir -p "$BASE" "$ROOTFS"

echo "[1/6] Preparing Alpine Linux..."

if [[ ! -f "$BASE/.installed" ]]; then
    wget -q --show-progress \
      "https://dl-cdn.alpinelinux.org/alpine/latest-stable/releases/x86_64/alpine-minirootfs-${ALPINE_VERSION}-x86_64.tar.gz" \
      -O "$BASE/alpine.tar.gz"

    tar -xzf "$BASE/alpine.tar.gz" -C "$ROOTFS"
    touch "$BASE/.installed"
    rm -f "$BASE/alpine.tar.gz"
else
    echo "Existing Alpine rootfs found."
fi

echo "[2/6] Installing PRoot..."

if [[ ! -x "$BASE/proot" ]]; then
    wget -q --show-progress \
      https://proot.gitlab.io/proot/bin/proot \
      -O "$BASE/proot"
    chmod +x "$BASE/proot"
fi

echo "[3/6] Configuring Alpine repositories..."

mkdir -p "$ROOTFS/etc/apk"

cat > "$ROOTFS/etc/apk/repositories" <<'EOF'
https://dl-cdn.alpinelinux.org/alpine/v3.24/main
https://dl-cdn.alpinelinux.org/alpine/v3.24/community
EOF

PROOT_ARGS=(
    -0
    -r "$ROOTFS"
    -b /proc:/proc
    -b /sys:/sys
    -b /dev:/dev
    -w /root
)

if [[ -f /etc/resolv.conf ]]; then
    PROOT_ARGS+=(-b /etc/resolv.conf:/etc/resolv.conf)
fi

run_alpine() {
    "$BASE/proot" "${PROOT_ARGS[@]}" "$@"
}

echo "[4/6] Updating Alpine and installing tools..."

run_alpine /bin/sh -c '
    apk update
    apk add bash
'

# Install individually so one unavailable package does not stop everything.
PACKAGES=(
    nano vim curl wget git
    python3 py3-pip build-base
    openssh
    iproute2 net-tools iputils
    traceroute bind-tools mtr
    htop procps
    coreutils findutils grep sed gawk
    less tmux screen
    tar gzip zip unzip file tree jq
    nmap whois tcpdump
    ca-certificates
)

for package in "${PACKAGES[@]}"; do
    echo "Installing: $package"
    if ! run_alpine /sbin/apk add "$package"; then
        echo "Skipped unavailable package: $package"
    fi
done

echo "[5/6] Configuring DRPH shell..."

mkdir -p "$ROOTFS/root/.config"

# APT-style compatibility wrapper; it translates commands to Alpine apk.
mkdir -p "$ROOTFS/usr/local/bin"

cat > "$ROOTFS/usr/local/bin/apt" <<'EOF'
#!/bin/sh
cmd="${1:-help}"

case "$cmd" in
    update)
        exec apk update
        ;;
    upgrade)
        exec apk upgrade
        ;;
    install)
        shift
        args=""
        for item in "$@"; do
            case "$item" in
                -y|--yes|-qq|--no-install-recommends) ;;
                *) args="$args $item" ;;
            esac
        done
        [ -n "$args" ] || {
            echo "Usage: apt install package..."
            exit 1
        }
        # Intentional word splitting for package arguments.
        # shellcheck disable=SC2086
        exec apk add $args
        ;;
    remove|uninstall)
        shift
        exec apk del "$@"
        ;;
    search)
        shift
        exec apk search "$@"
        ;;
    show|info)
        shift
        exec apk info "$@"
        ;;
    list)
        exec apk list
        ;;
    *)
        echo "DRPH APT compatibility"
        echo "Commands: update, upgrade, install, remove, search, show, list"
        echo "Note: this uses Alpine apk, not Debian APT."
        ;;
esac
EOF

chmod +x "$ROOTFS/usr/local/bin/apt"

cat > "$ROOTFS/root/.bashrc" <<'EOF'
# DRPH shell configuration
export PATH="/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
export EDITOR=nano
export VISUAL=nano
export PAGER=less

# Useful aliases
alias ll='ls -lah'
alias la='ls -A'
alias cls='clear'
alias ports='ss -tuln'
alias myip='ip addr'
alias route='ip route'
alias py='python3'
alias pip='python3 -m pip'

# Git branch for the prompt
__drph_git_branch() {
    git branch --show-current 2>/dev/null
}

# Dynamic two-line prompt
__drph_prompt() {
    local rc=$?
    local branch=""
    local status=""

    if command -v git >/dev/null 2>&1; then
        branch="$(__drph_git_branch)"
    fi

    if [[ -n "$branch" ]]; then
        branch=" \[\e[1;35m\] ${branch}\[\e[0m\]"
    fi

    if [[ "$rc" -ne 0 ]]; then
        status=" \[\e[1;31m\]✘ ${rc}\[\e[0m\]"
    else
        status=" \[\e[1;32m\]✔\[\e[0m\]"
    fi

    PS1="\[\e[1;36m\]┌──[\[\e[1;32m\]DRPH\[\e[1;36m\]]─[\[\e[1;37m\]\w\[\e[1;36m\]]${branch}${status}\n\[\e[1;36m\]└─\[\e[1;32m\]❯\[\e[0m\] "
}

PROMPT_COMMAND=__drph_prompt

# DRPH banner
clear
printf '\033[1;36m'
cat <<'BANNER'

 ____  ____  ____  _   _
|  _ \|  _ \|  _ \| | | |
| | | | |_) | |_) | |_| |
| |_| |  _ <|  __/|  _  |
|____/|_| \_\_|   |_| |_|

BANNER
printf '\033[0m'
echo -e "\033[1;32m        D R P H  T E R M I N A L\033[0m"
echo -e "\033[1;90m        Alpine Linux • PRoot Environment\033[0m"
echo
echo -e "  \033[1;36m[+]\033[0m Shell:       Bash"
echo -e "  \033[1;36m[+]\033[0m Package:     apk / apt wrapper"
echo -e "  \033[1;36m[+]\033[0m Editor:      nano"
echo -e "  \033[1;36m[+]\033[0m Network:     ip / ifconfig"
echo
echo -e "  \033[1;33mTip:\033[0m Type \033[1;37mhelp\033[0m or \033[1;37mapk info\033[0m to explore."
echo -e "  \033[1;90mType 'exit' to leave DRPH.\033[0m"
echo
EOF

cat > "$ROOTFS/root/.bash_profile" <<'EOF'
[[ -f ~/.bashrc ]] && source ~/.bashrc
EOF

echo "[6/6] Creating launcher..."

cat > "$HOME/drph" <<EOF
#!/bin/bash
BASE="\$HOME/alpine"

ARGS=(
    -0
    -r "\$BASE/rootfs"
    -b /proc:/proc
    -b /sys:/sys
    -b /dev:/dev
    -w /root
)

if [[ -f /etc/resolv.conf ]]; then
    ARGS+=(-b /etc/resolv.conf:/etc/resolv.conf)
fi

exec "\$BASE/proot" "\${ARGS[@]}" /bin/bash --login
EOF

chmod +x "$HOME/drph"

if ! grep -Fq 'alias drph=' "$HOME/.bashrc" 2>/dev/null; then
    echo "alias drph=\"\$HOME/drph\"" >> "$HOME/.bashrc"
fi

echo
echo "DRPH installation complete!"
echo "Launching DRPH..."
exec "$HOME/drph"
