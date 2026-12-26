# Managed developer environment. Sourced from Bash and Zsh.
# Do not edit by hand; re-run the installer to refresh this file.

DEV_SETUP_DATA_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/dev-setup"
DEV_SETUP_BIN_DIR="${DEV_SETUP_DATA_DIR}/bin"

case ":$PATH:" in
  *":$HOME/.local/bin:"*) ;;
  *) PATH="$HOME/.local/bin:$PATH" ;;
esac
case ":$PATH:" in
  *":$DEV_SETUP_BIN_DIR:"*) ;;
  *) PATH="$DEV_SETUP_BIN_DIR:$PATH" ;;
esac

# Put the current default Node on PATH without sourcing nvm.sh on every shell.
if [[ -d "$HOME/.nvm/versions/node" ]]; then
  _dev_node_ver=""
  if [[ -f "$HOME/.nvm/alias/default" ]]; then
    _dev_alias="$(tr -d '[:space:]' < "$HOME/.nvm/alias/default")"
    if [[ "$_dev_alias" == v* ]]; then
      _dev_node_ver="$_dev_alias"
    fi
  fi
  if [[ -z "$_dev_node_ver" || ! -x "$HOME/.nvm/versions/node/${_dev_node_ver}/bin/node" ]]; then
    _dev_node_ver="$(ls -1 "$HOME/.nvm/versions/node" 2>/dev/null | sort -V | tail -n1)"
  fi
  if [[ -n "$_dev_node_ver" && -d "$HOME/.nvm/versions/node/${_dev_node_ver}/bin" ]]; then
    case ":$PATH:" in
      *":$HOME/.nvm/versions/node/${_dev_node_ver}/bin:"*) ;;
      *) PATH="$HOME/.nvm/versions/node/${_dev_node_ver}/bin:$PATH" ;;
    esac
  fi
  unset _dev_node_ver _dev_alias
fi
export PATH

nvm() {
  unset -f nvm
  export NVM_DIR="$HOME/.nvm"
  # shellcheck disable=SC1091
  . "$NVM_DIR/nvm.sh"
  nvm "$@"
}

alias gs="git status"
alias gp="git push"
alias dcu="docker compose up -d"
alias dcd="docker compose down"
alias reload='[ -n "$ZSH_VERSION" ] && source "$HOME/.zshrc" || source "$HOME/.bashrc"'
alias cls="clear"
