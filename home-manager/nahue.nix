{
  config,
  pkgs,
  lib,
  ...
}:

let
  isDarwin = pkgs.stdenv.hostPlatform.isDarwin;
  pinentryPkg = if isDarwin then pkgs.pinentry_mac else pkgs.pinentry-curses;
  pinentryPath =
    if isDarwin then
      "${pinentryPkg}/Applications/pinentry-mac.app/Contents/MacOS/pinentry-mac"
    else
      "${pinentryPkg}/bin/pinentry-curses";
in
{
  imports = [
    ./git-identities.nix
  ];

  # Secrets are stored encrypted in ../secrets.yaml and decrypted at activation
  # time by sops-nix using the age key in ~/.config/sops/age/keys.txt. The
  # secret files live outside the world-readable Nix store.
  # CONTEXT7_API_KEY is currently only enabled on Darwin; add the XPS age
  # recipient to .sops.yaml before enabling the secret there.
  sops = {
    defaultSopsFile = ../secrets.yaml;
    age.keyFile = "${config.home.homeDirectory}/.config/sops/age/keys.txt";
    secrets = lib.mkIf isDarwin {
      context7_api_key = { };
      git_default_name = { };
      git_personal_name = { };
      git_personal_email = { };
      git_work_name = { };
      git_work_email = { };
    };
  };

  home = {
    username = "nahue";
    homeDirectory = if isDarwin then "/Users/nahue" else "/home/nahue";
    stateVersion = "25.11";
    sessionVariables = {
      NIX_FLAKE_DIR = "$HOME/Nix";
      SOPS_AGE_KEY_FILE = "${config.home.homeDirectory}/.config/sops/age/keys.txt";
    };

    # Mole's `mo clean` wipes KeePassXC's recent-database state, stored in
    # ~/Library/Caches/KeePassXC. Keep that dir in Mole's whitelist. Mole
    # rewrites this file itself, so it can't be a read-only home.file symlink:
    # seed Mole's defaults when absent, then append the entry idempotently.
    activation.keepassxcMoleWhitelist = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin (
      lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        whitelistFile="$HOME/.config/mole/whitelist"
        entry="~/Library/Caches/KeePassXC"

        run mkdir -p "$(dirname "$whitelistFile")"

        if [ ! -e "$whitelistFile" ]; then
          run cat > "$whitelistFile" <<'MOLE_WHITELIST_EOF'
        # Mole Whitelist - Protected paths won't be deleted
        # Default protections: Playwright browsers, HuggingFace models, Maven repo, Ollama models, Surge Mac, R renv, Finder metadata
        # Add one pattern per line to keep items safe.

        ~/Library/Caches/ms-playwright*
        ~/.gradle/caches/*
        ~/.gradle/daemon/*
        ~/.ollama/models/*
        ~/Library/Caches/com.nssurge.surge-mac/*
        ~/Library/Application Support/com.nssurge.surge-mac/*
        ~/Library/Caches/org.R-project.R/R/renv/*
        ~/Library/Caches/JetBrains*
        ~/Library/Caches/com.jetbrains.toolbox*
        ~/Library/Caches/tealdeer/tldr-pages
        ~/Library/Application Support/JetBrains*
        ~/Library/Caches/com.apple.finder
        ~/Library/Mobile Documents*
        FINDER_METADATA
        MOLE_WHITELIST_EOF
        fi

        if ! grep -qxF "$entry" "$whitelistFile" 2>/dev/null; then
          run printf '%s\n' "$entry" >> "$whitelistFile"
        fi
      ''
    );
  };

  home.file.".gnupg/gpg-agent.conf" = {
    text = ''
      pinentry-program ${pinentryPath}
    '';
    onChange = ''
      ${pkgs.gnupg}/bin/gpgconf --kill gpg-agent
    '';
  };

  programs = {
    zsh = {
      enable = true;
      autosuggestion = {
        enable = true;
      };
      syntaxHighlighting = {
        enable = true;
      };
      oh-my-zsh = {
        enable = true;
        theme = "robbyrussell";
        plugins = [
          "git"
          "docker"
        ];
      };
      shellAliases = {
        update = "~/Nix/update.sh";
      };
      initContent = ''
        export GPG_TTY=$(tty)
      ''
      + lib.optionalString isDarwin ''
        if [ -r "${config.sops.secrets.context7_api_key.path}" ]; then
          export CONTEXT7_API_KEY="$(cat "${config.sops.secrets.context7_api_key.path}")"
        fi
      '';
    };

    neovim = {
      enable = true;
      defaultEditor = true;
      viAlias = true;
      vimAlias = true;
      withNodeJs = true;
      withRuby = false;
      withPython3 = false;
      plugins = with pkgs.vimPlugins; [
        nvim-treesitter.withAllGrammars
      ];
      extraConfig = ''
        syntax on
        filetype plugin indent on
        set number
      '';
    };

    home-manager = {
      enable = true;
    };
  };
}
