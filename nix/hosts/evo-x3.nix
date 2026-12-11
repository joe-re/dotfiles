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
}
