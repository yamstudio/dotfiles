#!/usr/bin/env zsh
#
# Installs everything a fresh machine needs, then links the dotfiles.
# Safe to re-run: anything already present is skipped.
#
# Usage: setup/bootstrap.zsh [-n] [-h]
#   -n  dry run: print what would change without changing anything
#   -h  show this help

emulate -L zsh
setopt err_exit no_unset pipe_fail

readonly SCRIPT=${${(%):-%x}:A}
readonly SETUP=${SCRIPT:h}
integer DRY_RUN=0
WSL_CONF=/etc/wsl.conf

log() { print -u2 -r -- "$@" }

# Runs a command, or just prints it in dry-run mode.
run() {
  if (( DRY_RUN )); then
    log "  [dry-run] $*"
  else
    "$@"
  fi
}

usage() {
  sed -n '3,9p' $SCRIPT | sed 's/^# \{0,1\}//' >&2
}

# Downloads an installer completely before running it, so that a dropped
# connection can't execute half a script.
run_installer() {
  local url=$1
  shift
  if (( DRY_RUN )); then
    log "  [dry-run] download $url and run it with bash $*"
    return
  fi
  local tmp=$(mktemp)
  {
    curl -fsSL -o $tmp $url
    bash $tmp "$@"
  } always {
    rm -f -- $tmp
  }
}

install_packages() {
  local -a packages=(${${(f)"$(<$SETUP/packages/pacman.txt)"}:#\#*})
  log "[*] Installing pacman packages..."
  run sudo pacman -Syu --needed $packages
}

install_claude() {
  if [[ -x $HOME/.local/bin/claude ]]; then
    log "  [+] claude is already installed."
    return
  fi
  log "  [*] Installing claude..."
  run_installer https://claude.ai/install.sh
}

install_dotnet() {
  local dotnet=$HOME/.dotnet/dotnet
  if [[ -x $dotnet ]]; then
    log "  [+] .NET is already installed."
  else
    log "  [*] Installing the .NET SDK..."
    run_installer https://dot.net/v1/dotnet-install.sh \
      --channel 11.0 --install-dir $HOME/.dotnet
  fi
  if [[ -x $HOME/.dotnet/tools/dotnet-ef ]]; then
    log "  [+] dotnet-ef is already installed."
  else
    log "  [*] Installing dotnet-ef..."
    run $dotnet tool install --global dotnet-ef
  fi
}

install_az_extensions() {
  local ext
  for ext in dataprotection; do
    if [[ -d $HOME/.azure/cliextensions/$ext ]]; then
      log "  [+] az extension $ext is already installed."
    elif (( $+commands[az] )); then
      log "  [*] Installing az extension $ext..."
      run az extension add --name $ext
    else
      log "  [!] No az; skipping extension $ext."
    fi
  done
}

# Copies wsl.conf into place (it is root's, so no symlink), backing up any
# different one. Takes effect after "wsl --shutdown" on the Windows side.
install_wsl_conf() {
  local src=$SETUP/wsl.conf
  if [[ $(</proc/sys/kernel/osrelease) != *[Mm]icrosoft* ]]; then
    return
  fi
  if [[ -e $WSL_CONF && "$(<$WSL_CONF)" == "$(<$src)" ]]; then
    log "  [+] $WSL_CONF is up to date."
    return
  fi
  # A default user that doesn't exist would break logging in.
  if ! grep -qxF "default=$USER" $src; then
    log "  [!] $src names a different default user; not installing it."
    return
  fi
  if [[ -e $WSL_CONF ]]; then
    local backup=$HOME/.dotfiles-backup/wsl.conf.$(date +%Y%m%d%H%M%S)
    log "  [*] Backing up $WSL_CONF to $backup."
    run mkdir -p -- ${backup:h}
    run cp -- $WSL_CONF $backup
  fi
  log "  [*] Installing $WSL_CONF; run \"wsl --shutdown\" from Windows to apply."
  run sudo install -m 644 -- $src $WSL_CONF
}

main() {
  local -a opt_n opt_h
  zparseopts -D -E -- n=opt_n h=opt_h || { usage; exit 2 }
  if (( $#opt_h )); then
    usage
    exit 0
  fi
  if (( $#opt_n )); then
    DRY_RUN=1
  fi

  install_packages
  install_wsl_conf
  install_claude
  install_dotnet
  install_az_extensions
  $SETUP/install.sh $opt_n
}

main "$@"
