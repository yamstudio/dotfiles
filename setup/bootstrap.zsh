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
  if (( ! $+commands[pacman] )); then
    log "  [!] No pacman; skipping system packages."
    return
  fi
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
  install_claude
  install_dotnet
  install_az_extensions
  $SETUP/install.sh $opt_n
}

main "$@"
