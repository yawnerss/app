
#!/bin/bash

set -Eeuo pipefail

# ==================================================
#                 DRPH LINUX
#       ALPINE + BASH + PROOT INSTALLER
# ==================================================

BASE="$HOME/alpine"
ROOTFS="$BASE/rootfs"
VERSION="3.24.4"
ARCH="$(uname -m)"

CYAN='\033[1;36m'
GREEN='\033[1;32m'
YELLOW='\033[1;33m'
RED='\033[1;31m'
RESET='\033[0m'

banner() {
    printf "${CYAN}"
    cat <<'EOF'

 ____  ____  ____  _   _
|  _ \|  _ \|  _ \| | | |
| | | | |_) | |_) | |_| |
| |_| |  _ <|  __/|  _  |
|____/|_| \_\_|   |_| |_|

       D R P H   L I N U X
       ALPINE POWERED SYSTEM
       =====================

EOF
    printf "${RESET}"
}

status() {
    echo -e "${GREEN}[+] $1${RESET}"
}

error() {
    echo -e "${RED}[!] $1${RESET}"
    exit 1
}

banner

# ==================================================
# SYSTEM CHECK
# ==================================================

[[ "$ARCH" == "x86_64" ]] || error "Only x86_64 is supported."

for cmd in wget tar chmod mkdir; do
    command -v "$cmd" >/dev/null 2>&1 ||
        error "Missing host command: $cmd"
done

mkdir -p "$BASE" "$ROOTFS"

# ==================================================
# DOWNLOAD ALPINE
# ==================================================

if [[ ! -f "$BASE/.installed" ]]; then

    status "Downloading Alpine Linux $VERSION..."

    wget -q --show-progress \
      "https://dl-cdn.alpinelinux.org/alpine/latest-stable/releases/x86_64/alpine-minirootfs-${VERSION}-x86_64.tar.gz" \
      -O "$BASE/alpine.tar.gz"

    status "Extracting Alpine root filesystem..."

    tar -xzf "$BASE/alpine.tar.gz" -C "$ROOTFS"

    touch "$BASE/.installed"

else
    status "Existing Alpine installation detected."
fi

# ==================================================
# DOWNLOAD PROOT
# ==================================================

if [[ ! -x "$BASE/proot" ]]; then

    status "Downloading standalone PRoot..."

    wget -q \
      https://proot.gitlab.io/proot/bin/proot \
      -O "$BASE/proot"

    chmod +x "$BASE/proot"

fi

# ==================================================
# CONFIGURE REPOSITORIES
# ==================================================

status "Configuring Alpine repositories..."

mkdir -p "$ROOTFS/etc/apk"

cat > "$ROOTFS/etc/apk/repositories" <<'EOF'
https://dl-cdn.alpinelinux.org/alpine/v3.24/main
https://dl-cdn.alpinelinux.org/alpine/v3.24/community
EOF

# ==================================================
# PROOT CONFIGURATION
# ==================================================

PROOT_ARGS=(
    -0
    -r "$ROOTFS"
    -b /proc:/proc
    -b /sys:/sys
    -b /dev:/dev
    -w /root
)

# ==================================================
# INSTALL PACKAGES
# ==================================================

status "Installing Bash and DRPH utilities..."

"$BASE/proot" "${PROOT_ARGS[@]}" /bin/sh -c '
set -e

apk update

apk add \
    bash \
    nano \
    vim \
    curl \
    wget \
    git \
    python3 \
    py3-pip \
    build-base \
    openssh-client \
    openssh-server \
    iproute2 \
    net-tools \
    iputils \
    traceroute \
    bind-tools \
    mtr \
    htop \
    procps \
    coreutils \
    findutils \
    grep \
    sed \
    gawk \
    less \
    tmux \
    screen \
    tar \
    gzip \
    zip \
    unzip \
    file \
    tree \
    jq \
    nmap \
    whois \
    tcpdump \
    ca-certificates
'

# ==================================================
# CREATE APT COMPATIBILITY WRAPPER
# ==================================================

status "Configuring APT-style package commands..."

mkdir -p "$ROOTFS/usr/local/bin"

cat > "$ROOTFS/usr/local/bin/apt" <<'APT'
#!/bin/bash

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
        args=()

        for arg in "$@"; do
            case "$arg" in
                -y|--yes|-qq)
                    ;;
                *)
                    args+=("$arg")
                    ;;
            esac
        done

        [[ ${#args[@]} -gt 0 ]] || {
            echo "Usage: apt install package"
            exit 1
        }

        exec apk add "${args[@]}"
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
        echo "DRPH Package Manager"
        echo "--------------------"
        echo "apt update"
        echo "apt upgrade"
        echo "apt install package"
        echo "apt install -y package"
        echo "apt remove package"
        echo "apt search package"
        echo "apt show package"
        ;;
esac
APT

chmod +x "$ROOTFS/usr/local/bin/apt"

# ==================================================
# BASH CONFIGURATION
# ==================================================

status "Configuring DRPH Bash..."

cat > "$ROOTFS/root/.bashrc" <<'BASHRC'

export TERM="${TERM:-xterm-256color}"
export EDITOR=nano
export VISUAL=nano

export PS1='\[\e[1;32m\]root@DRPH\[\e[0m\]:\[\e[1;34m\]\w\[\e[0m\]# '

alias ll='ls -lah'
alias la='ls -A'
alias cls='clear'
alias ports='ss -tulnp'
alias myip='ip addr'
alias route='ip route'
alias py='python3'
alias pip='python3 -m pip'
alias update='apt update && apt upgrade'

drph_banner() {
    printf '\033[1;36m'

    cat <<'BANNER'

 ____  ____  ____  _   _
|  _ \|  _ \|  _ \| | | |
| | | | |_) | |_) | |_| |
| |_| |  _ <|  __/|  _  |
|____/|_| \_\_|   |_| |_|

       D R P H   L I N U X
       ALPINE POWERED SYSTEM
       =====================

BANNER

    printf '\033[0m'

    echo "Welcome to DRPH Linux!"
    echo "Shell: Bash"
    echo "Package interface: apt compatibility"
    echo "Default editor: nano"
    echo
}

drph_banner

BASHRC

cat > "$ROOTFS/root/.bash_profile" <<'PROFILE'
if [ -f ~/.bashrc ]; then
    source ~/.bashrc
fi
PROFILE

# ==================================================
# CREATE PERMANENT LAUNCHER
# ==================================================

status "Creating DRPH launcher..."

cat > "$HOME/drph" <<'LAUNCHER'
#!/bin/bash

BASE="$HOME/alpine"

if [[ ! -x "$BASE/proot" || ! -d "$BASE/rootfs" ]]; then
    echo "DRPH is not installed."
    exit 1
fi

exec "$BASE/proot" -0 \
    -r "$BASE/rootfs" \
    -b /proc:/proc \
    -b /sys:/sys \
    -b /dev:/dev \
    -w /root \
    /bin/bash --login
LAUNCHER

chmod +x "$HOME/drph"

# ==================================================
# HOST SHORTCUT
# ==================================================

if [[ -f "$HOME/.bashrc" ]] &&
   ! grep -Fq 'alias drph="$HOME/drph"' "$HOME/.bashrc"; then
    echo 'alias drph="$HOME/drph"' >> "$HOME/.bashrc"
fi

# ==================================================
# COMPLETE
# ==================================================

echo
echo -e "${GREEN}"
echo "=========================================="
echo "       DRPH LINUX INSTALLED!"
echo "=========================================="
echo " Alpine: $VERSION"
echo " Shell: Bash"
echo " Launcher: ~/drph"
echo " Rootfs: ~/alpine/rootfs"
echo "=========================================="
echo -e "${RESET}"

exec "$HOME/drph"
