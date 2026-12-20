{ config, pkgs, lib, critPkg, herdrPkg, hermesPkg, ... }:

let
  dotfiles = "${config.home.homeDirectory}/dotfiles";
in
{
  # home.username / home.homeDirectory are injected from flake.nix

  home.stateVersion = "24.11";

  home.packages = with pkgs; [
    # Common
    git
    neovim
    ghq
    tmux
    ripgrep   # telescope live_grep
    fd        # telescope find_files
    fzf       # fuzzy finder (Ctrl+T / Ctrl+R / Alt+C)
    starship  # zsh prompt (initialized in config/zsh/zshrc)
    marp-cli  # markdown presentation converter (used by marp.nvim)
    critPkg   # local-first code review UI for AI agents
    herdrPkg  # terminal workspace manager for AI coding agents
    hermesPkg # Hermes Agent (Nous Research), e.g. against the local Strata model
  ]
  ++ lib.optionals pkgs.stdenv.isDarwin [
    # Add macOS-only packages here
  ]
  ++ lib.optionals pkgs.stdenv.isLinux [
    # Add Linux-only packages here
    socat     # Claude Code's Bash sandbox (with bubblewrap) on Linux; used by `llm claude`
    # macOS uses the .app from ghostty.org. Shells here do not source
    # hm-session-vars.sh, so bake fcitx5's IM variables into the binary
    # itself: however ghostty is started, Japanese input works.
    (symlinkJoin {
      name = "ghostty-fcitx";
      paths = [ ghostty ];
      nativeBuildInputs = [ makeWrapper ];
      postBuild = ''
        wrapProgram $out/bin/ghostty \
          --set GTK_IM_MODULE fcitx \
          --set QT_IM_MODULE fcitx \
          --set XMODIFIERS @im=fcitx \
          --prefix GTK_PATH : "${config.home.profileDirectory}/lib/gtk-4.0"
      '';
    })
    hackgen-nf-font             # fonts referenced by config/ghostty/config
    nerd-fonts.jetbrains-mono
    # Fallback for symbols neither font has, e.g. Claude Code's "⏵⏵" (U+23F5).
    (noto-fonts.override { variants = [ "NotoSansSymbols2" ]; })
    # GTK_PATH above: GTK4 only scans its own store path for IM modules,
    # so point it at fcitx5-gtk's libim-fcitx5.so in the profile.
    #
    # Start ghostty as a transient systemd user unit, without its log spam.
    # `setsid -f` is not enough: when launched via `wsl.exe ... ghostty-launch`
    # from Win+R, WSL kills the session's processes as wsl.exe exits.
    (writeShellScriptBin "ghostty-launch" ''
      exec systemd-run --user --collect --quiet \
        -E PATH -E WAYLAND_DISPLAY -E DISPLAY -E LANG \
        -p StandardOutput=null -p StandardError=null \
        ghostty "$@"
    '')
    # macOS-style pbcopy / pbpaste. Under WSL they use the Windows clipboard
    # through PowerShell (clip.exe mangles non-ASCII text); elsewhere they use
    # wl-clipboard or xclip if installed.
    (writeShellScriptBin "pbcopy" ''
      if grep -qi microsoft /proc/sys/kernel/osrelease 2>/dev/null; then
        cd /mnt/c && exec powershell.exe -NoProfile -NonInteractive -Command \
          '[Console]::InputEncoding = [Text.UTF8Encoding]::new($false); Set-Clipboard -Value ([Console]::In.ReadToEnd())'
      elif [ -n "''${WAYLAND_DISPLAY-}" ] && command -v wl-copy >/dev/null; then
        exec wl-copy
      elif command -v xclip >/dev/null; then
        exec xclip -selection clipboard
      else
        echo "pbcopy: no clipboard tool found" >&2; exit 1
      fi
    '')
    (writeShellScriptBin "pbpaste" ''
      if grep -qi microsoft /proc/sys/kernel/osrelease 2>/dev/null; then
        cd /mnt/c && powershell.exe -NoProfile -NonInteractive -Command \
          '[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false); [Console]::Out.Write((Get-Clipboard -Raw))' \
          | sed 's/\r$//'
      elif [ -n "''${WAYLAND_DISPLAY-}" ] && command -v wl-paste >/dev/null; then
        exec wl-paste --no-newline
      elif command -v xclip >/dev/null; then
        exec xclip -selection clipboard -o
      else
        echo "pbpaste: no clipboard tool found" >&2; exit 1
      fi
    '')
  ];

  # Wire ~/dotfiles/config/* → ~/.config/* via out-of-store symlinks.
  # mkOutOfStoreSymlink points directly at dotfiles instead of going through
  # the nix store, so edits take effect immediately (no home-manager switch).
  xdg.configFile = {
    "git".source =
      config.lib.file.mkOutOfStoreSymlink "${dotfiles}/config/git";
    "tmux".source =
      config.lib.file.mkOutOfStoreSymlink "${dotfiles}/config/tmux";
    "nvim".source =
      config.lib.file.mkOutOfStoreSymlink "${dotfiles}/config/nvim";
    # herdr writes logs/sockets/session state into ~/.config/herdr at runtime,
    # so link only config.toml instead of the whole directory.
    "ghostty".source =
      config.lib.file.mkOutOfStoreSymlink "${dotfiles}/config/ghostty";
    "herdr/config.toml".source =
      config.lib.file.mkOutOfStoreSymlink "${dotfiles}/config/herdr/config.toml";
    "rex/init.lua".source =
      config.lib.file.mkOutOfStoreSymlink "${dotfiles}/config/rex/init.lua";
  } // lib.optionalAttrs pkgs.stdenv.isLinux {
    # Included from config/ghostty/config via `config-file = ?../ghostty-platform/config`.
    # The link name differs from the repo dir on purpose: ghostty also resolves
    # the include next to the symlink's target, where ghostty-linux would match.
    "ghostty-platform".source =
      config.lib.file.mkOutOfStoreSymlink "${dotfiles}/config/ghostty-linux";
  };

  # Claude Code looks for skills under ~/.claude/skills (not under XDG).
  # zshrc is symlinked here too; ~/.zshrc.local is left untracked for per-host overrides.
  home.file = {
    ".claude/skills".source =
      config.lib.file.mkOutOfStoreSymlink "${dotfiles}/config/claude/skills";
    ".claude/commands".source =
      config.lib.file.mkOutOfStoreSymlink "${dotfiles}/config/claude/commands";
    ".zshrc".source =
      config.lib.file.mkOutOfStoreSymlink "${dotfiles}/config/zsh/zshrc";
  };

  # Let fontconfig discover fonts installed via home.packages (ghostty on Linux).
  fonts.fontconfig.enable = pkgs.stdenv.hostPlatform.isLinux;

  # Non-NixOS Linux: expose Nix's Mesa at /run/opengl-driver so GUI apps
  # (ghostty) can load an EGL driver. Needs a one-time
  # `sudo $(which non-nixos-gpu-setup)` after home-switch.
  targets.genericLinux = lib.mkIf pkgs.stdenv.hostPlatform.isLinux {
    enable = true;
    gpu.enable = true;
  };

  # Japanese input for Linux GUI apps (ghostty under WSLg): the Windows IME
  # does not reach WSLg windows, so run fcitx5 + mozc on the Linux side.
  i18n.inputMethod = lib.mkIf pkgs.stdenv.hostPlatform.isLinux {
    enable = true;
    type = "fcitx5";
    fcitx5 = {
      addons = with pkgs; [ fcitx5-mozc fcitx5-gtk ];
      # The stock unit hangs off graphical-session.target, which never starts
      # under WSL; fcitx5-wslg below replaces it.
      systemd.enable = false;
      settings.inputMethod = {
        GroupOrder."0" = "Default";
        "Groups/0" = {
          Name = "Default";
          "Default Layout" = "us";
          DefaultIM = "mozc";
        };
        "Groups/0/Items/0".Name = "keyboard-us";
        "Groups/0/Items/1".Name = "mozc";
      };
    };
  };

  systemd.user.services.fcitx5-wslg = lib.mkIf pkgs.stdenv.hostPlatform.isLinux {
    Unit = {
      Description = "Fcitx5 input method (WSLg)";
      # Keep retrying while WSLg's X server is down; don't hit the start limit.
      StartLimitIntervalSec = 0;
    };
    Service = {
      # WSLg's compositor refuses zwp_input_method_v1, and fcitx5 quits when
      # that connection drops, so stay on XWayland. GTK apps still reach
      # fcitx5 over D-Bus through GTK_IM_MODULE=fcitx.
      ExecStart = "${config.i18n.inputMethod.package}/bin/fcitx5 --disable=wayland,waylandim";
      Environment = [ "DISPLAY=:0" ];
      # When WSLg restarts its X server (e.g. after sleep), fcitx5 logs
      # "All display connections are gone" and exits with status 0, which
      # on-failure does not restart.
      Restart = "always";
      RestartSec = 3;
    };
    Install.WantedBy = [ "default.target" ];
  };

  # WSL only: AutoHotkey runs on Windows at login, before WSL may be up, so
  # copy the script to the Windows profile instead of reading it via
  # \\wsl.localhost. The Startup shortcut points at the copy; reload
  # AutoHotkey (#SingleInstance Force) whenever the script changes.
  home.activation.autohotkey = lib.mkIf pkgs.stdenv.hostPlatform.isLinux (
    lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      if grep -qi microsoft /proc/sys/kernel/osrelease 2>/dev/null; then
        winHome=$(cd /mnt/c && /mnt/c/Windows/System32/cmd.exe /c 'echo %USERPROFILE%' 2>/dev/null | tr -d '\r')
        if [ -n "$winHome" ]; then
          ahkSrc="${dotfiles}/config/autohotkey/ime-toggle.ahk"
          ahkDir="$(/usr/bin/wslpath "$winHome")/.config/autohotkey"
          if ! cmp -s "$ahkSrc" "$ahkDir/ime-toggle.ahk"; then
            run mkdir -p "$ahkDir"
            run cp "$ahkSrc" "$ahkDir/ime-toggle.ahk"
            # Launch through Start-Process: an .exe run directly (or via
            # `cmd /c start`) passes its handles on to AutoHotkey, and the
            # interop relay then blocks activation until AutoHotkey exits.
            ahkExe="$winHome\AppData\Local\Programs\AutoHotkey\v2\AutoHotkey64.exe"
            ahkScript=$(/usr/bin/wslpath -w "$ahkDir/ime-toggle.ahk")
            if [ -z "''${DRY_RUN-}" ]; then
              (cd /mnt/c && /mnt/c/Windows/System32/WindowsPowerShell/v1.0/powershell.exe -NoProfile -Command \
                "Start-Process -FilePath '$ahkExe' -ArgumentList '\"$ahkScript\"'" \
                </dev/null >/dev/null 2>&1) || true
            fi
          fi
        fi
      fi
    ''
  );

  # Run bin/dev-cleanup once a day (macOS): removes worktrees whose PR is merged
  # and prunes the Docker build cache. Log: ~/Library/Logs/dev-cleanup.log
  launchd.agents.dev-cleanup = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
    enable = true;
    config = {
      ProgramArguments = [ "${dotfiles}/bin/dev-cleanup" "run" ];
      StartCalendarInterval = [ { Hour = 12; Minute = 0; } ];
      StandardOutPath = "${config.home.homeDirectory}/Library/Logs/dev-cleanup.log";
      StandardErrorPath = "${config.home.homeDirectory}/Library/Logs/dev-cleanup.log";
      EnvironmentVariables.PATH = lib.concatStringsSep ":" [
        "${config.home.profileDirectory}/bin"
        "${config.home.homeDirectory}/.asdf/shims"
        "/opt/homebrew/bin"
        "/usr/local/bin"
        "/usr/bin"
        "/bin"
        "/usr/sbin"
        "/sbin"
      ];
    };
  };

  programs.home-manager.enable = true;
}
