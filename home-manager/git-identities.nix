{
  config,
  lib,
  pkgs,
  ...
}:

# Deploys the git identity setup from ./../git-identities so that git commits
# and SSH auth use the right identity (personal vs work) based on repo path.
#
# Layout on disk (see ../git-identities/keys/README.md for details):
#   ~/.gitconfig                                -> selects identity via includeIf
#   ~/.ssh/config                                -> includes the git-identities ssh config
#   ~/.config/git-identities/personal.gitconfig  -> personal identity (GPG signing)
#   ~/.config/git-identities/work.gitconfig      -> work identity (SSH signing)
#   ~/.config/git-identities/ssh/config          -> github-personal / github-work host aliases
#   ~/.config/git-identities/keys/*.pub          -> public keys referenced above
#   ~/.config/git-identities/allowed_signers     -> maps identities to SSH keys for signature verification
#
# Git user names and emails are stored encrypted in ../secrets.yaml and
# substituted into the checked-in templates via sops-nix at activation time.
#
# All files are force-written, taking priority over anything already present
# on disk at those paths.
let
  isDarwin = pkgs.stdenv.hostPlatform.isDarwin;

  forced = attrs: lib.mapAttrs (_: v: v // { force = true; }) attrs;

  # Some tools that read these files (notably git's gpg.ssh signing-key
  # resolution) do not reliably expand a leading `~`, even though git's own
  # includeIf.path and ssh's IdentityFile do. To be safe and consistent, every
  # file under ./../git-identities is deployed through this helper, which
  # substitutes `~/` for the real, platform-correct home directory
  # (config.home.homeDirectory) at build time. The checked-in files keep `~`
  # for readability/portability.
  withExpandedHome =
    path: builtins.replaceStrings [ "~/" ] [ "${config.home.homeDirectory}/" ] (builtins.readFile path);

  renderGitConfig =
    path: replacements:
    builtins.replaceStrings (builtins.attrNames replacements) (builtins.attrValues replacements) (
      withExpandedHome path
    );
in
{
  sops.templates = lib.optionalAttrs isDarwin {
    gitConfig = {
      content = renderGitConfig ../git-identities/.gitconfig {
        "__GIT_DEFAULT_NAME__" = config.sops.placeholder.git_default_name;
        "__GIT_PERSONAL_EMAIL__" = config.sops.placeholder.git_personal_email;
      };
    };
    gitConfigPersonal = {
      content = renderGitConfig ../git-identities/personal.gitconfig {
        "__GIT_PERSONAL_NAME__" = config.sops.placeholder.git_personal_name;
        "__GIT_PERSONAL_EMAIL__" = config.sops.placeholder.git_personal_email;
      };
    };
    gitConfigWork = {
      content = renderGitConfig ../git-identities/work.gitconfig {
        "__GIT_WORK_NAME__" = config.sops.placeholder.git_work_name;
        "__GIT_WORK_EMAIL__" = config.sops.placeholder.git_work_email;
      };
    };
  };

  home.file =
    forced {
      ".ssh/config".text = withExpandedHome ../git-identities/ssh/config;
      ".config/git-identities/allowed_signers".text = withExpandedHome ../git-identities/allowed_signers;
      ".config/git/ignore".text = withExpandedHome ../git-identities/gitignore_global;

      # Placeholder public keys — replace with real keys, then this file's
      # contents can be deleted (or the placeholders overwritten in-repo).
      ".config/git-identities/keys/personal_github.pub".text = ''
        ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIJr7n9CSeiGCawxLQhalJ0ooka4/5G+36VKNIvnMCyWT
      '';
      ".config/git-identities/keys/work_github.pub".text = ''
        ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIH4XpPLQllEJIJurapIK/PHZHpUlQ2jlUD5uAGIJmKy6
      '';
      ".config/git-identities/keys/work_signing.pub".text = ''
        ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIH4XpPLQllEJIJurapIK/PHZHpUlQ2jlUD5uAGIJmKy6
      '';
    }
    // lib.optionalAttrs isDarwin (forced {
      ".gitconfig".source = config.lib.file.mkOutOfStoreSymlink config.sops.templates.gitConfig.path;
      ".config/git-identities/personal.gitconfig".source =
        config.lib.file.mkOutOfStoreSymlink config.sops.templates.gitConfigPersonal.path;
      ".config/git-identities/work.gitconfig".source =
        config.lib.file.mkOutOfStoreSymlink config.sops.templates.gitConfigWork.path;
    });
}
