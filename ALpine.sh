
#!/bin/bash

set -Eeuo pipefail

# =====================================================
#                  DRPH LINUX INSTALLER
#             Alpine Linux + PRoot Environment
# =====================================================

BASE="$HOME/alpine"
ROOTFS="$BASE/rootfs"
VERSION="3.24.4"

GREEN='\033[1;32m'
CYAN='\033[1;36m'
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

warning() {
    echo -e "${YELLOW}[!] $1${RESET}"
}

error() {
    echo -e "${RED}[ERROR] $1${RESET}"
    exit 1
}

banner

# =====================================================
# SYSTEM REQUIREMENTS
# =====================================================

[[ "$(uname -m)" == "x86_64" ]] ||
    error "This installer supports x86_64 only."

for cmd in wget tar chmod mkdir cp; do
    command -v "$cmd" >/dev/null 2>&1 ||
        error "Missing host command: $cmd"
done

mkdir -p "$BASE" "$ROOTFS"

# =====================================================
# INSTALL ALPINE ROOTFS
# Preserve existing installation
# =====================================================

if [[ -x "$BASE/proot" && -f "$ROOTFS/etc/alpine-release" ]]; then

    status "Existing Alpine installation detected."

else

    status "Downloading Alpine Linux $VERSION..."

    wget -q --show-progress \
    "https://dl-cdn.alpinelinux.org/alpine/latest-stable/releases/x86_64/alpine-minirootfs-${VERSION}-x86_64.tar.gz" \
    -O "$BASE/alpine.tar.gz"

    status "Extracting Alpine..."

    mkdir -p "$ROOTFS"

    tar -xzf "$BASE/alpine.tar.gz" -C "$ROOTFS"

fi

# =====================================================
# INSTALL PROOT
# =====================================================

if [[ ! -x "$BASE/proot" ]]; then

    status "Downloading PRoot..."

    wget -q \
    https://proot.gitlab.io/proot/bin/proot \
    -O "$BASE/proot"

    chmod +x "$BASE/proot"

fi

# =====================================================
# CONFIGURE ALPINE REPOSITORIES
# =====================================================

status "Configuring repositories..."

mkdir -p "$ROOTFS/etc/apk"

cat > "$ROOTFS/etc/apk/repositories" <<'EOF'
https://dl-cdn.alpinelinux.org/alpine/v3.24/main
https://dl-cdn.alpinelinux.org/alpine/v3.24/community
EOF

# =====================================================
# DNS PATCH
# IMPORTANT: Copy host DNS before APK commands
# =====================================================

status "Applying DNS configuration..."

mkdir -p "$ROOTFS/etc"

if [[ -f /etc/resolv.conf ]]; then

    cp -L /etc/resolv.conf "$ROOTFS/etc/resolv.conf"

else

    warning "Host resolv.conf unavailable. Using fallback DNS."

    cat > "$ROOTFS/etc/resolv.conf" <<'EOF'
nameserver 8.8.8.8
nameserver 8.8.4.4
EOF

fi

echo "Alpine DNS configuration:"
cat "$ROOTFS/etc/resolv.conf"

# =====================================================
# PROOT ARGUMENTS
# =====================================================

PROOT_ARGS=(
    -0
    -r "$ROOTFS"
    -b /proc:/proc
    -b /sys:/sys
    -b /dev:/dev
    -w /root
)

# =====================================================
# UPDATE APK
# =====================================================

status "Updating Alpine package indexes..."

"$BASE/proot" "${PROOT_ARGS[@]}" \
    /bin/sh -c 'apk update'

# =====================================================
# INSTALL CORE TOOLS
# =====================================================

status "Installing DRPH core utilities..."

"$BASE/proot" "${PROOT_ARGS[@]}" \
    /bin/sh -c '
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
    openssh \
    iproute2 \
    net-tools \
    iputils \
    traceroute \
    bind-tools \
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
    ca-certificates
'

# =====================================================
# INSTALL OPTIONAL NETWORK TOOLS
# =====================================================

status "Installing additional network utilities..."

"$BASE/proot" "${PROOT_ARGS[@]}" \
    /bin/sh -c '
apk add mtr nmap whois tcpdump
' || warning "Some optional network tools could not be installed."

# =====================================================
# APT COMPATIBILITY WRAPPER
# APT-style commands translated to APK
# =====================================================

status "Creating APT compatibility command..."

mkdir -p "$ROOTFS/usr/local/bin"

cat > "$ROOTFS/usr/local/bin/apt" <<'APT'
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

        for arg in "$@"; do
            case "$arg" in
                -y|--yes|-qq|--no-install-recommends)
                    ;;
                *)
                    args="$args $arg"
                    ;;
            esac
        done

        if [ -z "$args" ]; then
            echo "Usage: apt install package"
            exit 1
        fi

        # Intentional word splitting for package arguments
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

# =====================================================
# BASH CONFIGURATION
# =====================================================

status "Configuring DRPH Bash..."

cat > "$ROOTFS/root/.bashrc" <<'BASHRC'

export TERM="${TERM:-xterm-256color}"
export EDITOR=nano
export VISUAL=nano
export PATH="/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"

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
    echo "Shell       : Bash"
    echo "Editor      : Nano"
    echo "Package CLI : APT compatibility"
    echo
}

drph_banner

BASHRC

cat > "$ROOTFS/root/.bash_profile" <<'PROFILE'
if [ -f ~/.bashrc ]; then
    source ~/.bashrc
fi
PROFILE

# =====================================================
# CREATE PERSISTENT DRPH LAUNCHER
# Refresh DNS every launch
# =====================================================

status "Creating DRPH launcher..."

cat > "$HOME/drph" <<'LAUNCHER'
#!/bin/bash

BASE="$HOME/alpine"
ROOTFS="$BASE/rootfs"

if [[ ! -x "$BASE/proot" || ! -d "$ROOTFS" ]]; then
    echo "DRPH is not installed correctly."
    exit 1
fi

# Refresh DNS from host before entering Alpine
mkdir -p "$ROOTFS/etc"

if [[ -f /etc/resolv.conf ]]; then
    cp -L /etc/resolv.conf "$ROOTFS/etc/resolv.conf"
fi

exec "$BASE/proot" -0 \
    -r "$ROOTFS" \
    -b /proc:/proc \
    -b /sys:/sys \
    -b /dev:/dev \
    -w /root \
    /bin/bash --login
LAUNCHER

chmod +x "$HOME/drph"

# =====================================================
# HOST SHELL SHORTCUT
# =====================================================

if [[ -f "$HOME/.bashrc" ]] &&
   ! grep -Fq 'alias drph="$HOME/drph"' "$HOME/.bashrc"; then

    echo 'alias drph="$HOME/drph"' >> "$HOME/.bashrc"

fi

# =====================================================
# INSTALLATION COMPLETE
# =====================================================

echo
echo -e "${GREEN}"
echo "=============================================="
echo "           DRPH LINUX INSTALLED!"
echo "=============================================="
echo " Alpine       : $VERSION"
echo " Architecture : $ARCH"
echo " Shell        : Bash"
echo " Editor       : Nano"
echo " Package CLI  : APT compatibility"
echo " Launcher     : ~/drph"
echo " Rootfs       : ~/alpine/rootfs"
echo "=============================================="
echo -e "${RESET}"

status "Launching DRPH..."

exec "$HOME/drph"
