# EVO-X3 (Windows 11 + WSL2) only.
{ config, ... }:

let
  dotfiles = "${config.home.homeDirectory}/dotfiles";
in
{
  # Tells Claude Code which work belongs on the Windows side (GPU, Flutter
  # builds, ...). Other hosts get no user-level CLAUDE.md.
  home.file.".claude/CLAUDE.md".source =
    config.lib.file.mkOutOfStoreSymlink "${dotfiles}/config/claude/CLAUDE.evo-x3.md";

  # ssh-agent as a systemd user service, so the key's passphrase is asked
  # once per WSL boot. Shells here are not managed by home-manager and never
  # see SSH_AUTH_SOCK, so ~/.ssh/config points ssh at the socket directly and
  # adds keys to the agent on first use.
  services.ssh-agent.enable = true;

  programs.ssh = {
    enable = true;
    enableDefaultConfig = false;
    settings."*" = {
      AddKeysToAgent = "yes";
      IdentityAgent = "\${XDG_RUNTIME_DIR}/${config.services.ssh-agent.socket}";
    };
  };
}
