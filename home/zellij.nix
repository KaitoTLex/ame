# zellij, themed by stylix and keyed like vim. This lives in the shared home
# config so a session on any ame host reads the same theme and keys, whether
# it started locally or over ssh. kronii adds a host-specific zjstatus bar
# using the same Suisei-inspired palette as the rest of its desktop.
{
  config,
  lib,
  osConfig,
  pkgs,
  ...
}:
let
  isKronii = osConfig.networking.hostName == "kronii";

  # Nix does not re-indent multi-line interpolations inside indented strings,
  # so indent the shared zjstatus block explicitly.
  indent =
    n: text:
    let
      padding = lib.fixedWidthString n " " "";
    in
    lib.concatMapStringsSep "\n" (line: padding + line) (lib.splitString "\n" text);

  # The zjstatus bar shared by the kronii and welcome layouts.
  zjstatusConfig =
    label:
    indent 16 ''
      format_left   "{mode}#[fg=#a5c7f0,bg=#071b33]  ${label} #[fg=#6086b2] {session} "
      format_center "{tabs}"
      format_right  "{command_git_branch}#[fg=#ca9ee6,bg=#020a1c]#[fg=#020a1c,bg=#ca9ee6,bold] 󰥔 {datetime} "
      format_space  "#[bg=#020a1c]"

      // Keep a single shell clean; bring back frames for splits,
      // scrolling, search and fullscreen.
      hide_frame_for_single_pane        "true"
      hide_frame_except_for_search      "true"
      hide_frame_except_for_scroll      "true"
      hide_frame_except_for_fullscreen  "true"

      mode_normal       "#[fg=#020a1c,bg=#61a8cc,bold]  {name} #[fg=#61a8cc,bg=#071b33]"
      mode_locked       "#[fg=#020a1c,bg=#e78284,bold]  {name} #[fg=#e78284,bg=#071b33]"
      mode_resize       "#[fg=#020a1c,bg=#ccdfed,bold]  {name} #[fg=#ccdfed,bg=#071b33]"
      mode_pane         "#[fg=#020a1c,bg=#a6d189,bold]  {name} #[fg=#a6d189,bg=#071b33]"
      mode_tab          "#[fg=#020a1c,bg=#81c8be,bold]  {name} #[fg=#81c8be,bg=#071b33]"
      mode_scroll       "#[fg=#020a1c,bg=#ca9ee6,bold]  {name} #[fg=#ca9ee6,bg=#071b33]"
      mode_enter_search "#[fg=#020a1c,bg=#ccdfed,bold]  {name} #[fg=#ccdfed,bg=#071b33]"
      mode_search       "#[fg=#020a1c,bg=#ccdfed,bold]  {name} #[fg=#ccdfed,bg=#071b33]"
      mode_rename_tab   "#[fg=#020a1c,bg=#61a8cc,bold]  {name} #[fg=#61a8cc,bg=#071b33]"
      mode_rename_pane  "#[fg=#020a1c,bg=#61a8cc,bold]  {name} #[fg=#61a8cc,bg=#071b33]"
      mode_session      "#[fg=#020a1c,bg=#ca9ee6,bold]  {name} #[fg=#ca9ee6,bg=#071b33]"
      mode_move         "#[fg=#020a1c,bg=#a6d189,bold]  {name} #[fg=#a6d189,bg=#071b33]"
      mode_prompt       "#[fg=#020a1c,bg=#81c8be,bold]  {name} #[fg=#81c8be,bg=#071b33]"
      mode_tmux         "#[fg=#020a1c,bg=#61a8cc,bold]  {name} #[fg=#61a8cc,bg=#071b33]"

      tab_normal   "#[fg=#6086b2,bg=#020a1c] {index} {name}{fullscreen_indicator}{sync_indicator}{floating_indicator} "
      tab_active   "#[fg=#020a1c,bg=#61a8cc,bold] {index} {name}{fullscreen_indicator}{sync_indicator}{floating_indicator} #[fg=#61a8cc,bg=#020a1c]"
      tab_rename   "#[fg=#020a1c,bg=#ca9ee6,bold] {index} {name} "
      tab_separator ""

      tab_sync_indicator       " "
      tab_fullscreen_indicator " "
      tab_floating_indicator   " "

      command_git_branch_command    "git rev-parse --abbrev-ref HEAD"
      command_git_branch_format     "#[fg=#81c8be,bg=#020a1c]  {stdout} "
      command_git_branch_interval   "5"
      command_git_branch_rendermode "static"
      command_git_branch_cwd        "{focused_pane_cwd}"

      datetime          "#[fg=#020a1c,bg=#ca9ee6,bold] {format} "
      datetime_format   "%a %d %b  %H:%M"
      datetime_timezone "America/New_York"
    '';

  # zellij with the welcome banner rebranded to kronii.
  zellijKronii = pkgs.callPackage ../pkgs/zellij-kronii { };

  # zjstatus asks for permissions on first launch. Pre-grant all of them in
  # zellij's permission cache so the prompt never appears. The cache key is
  # the plugin's location, which is also what `plugins.zjstatus` registers.
  zjstatusPermissions = [
    "ReadApplicationState"
    "ChangeApplicationState"
    "OpenFiles"
    "RunCommands"
    "OpenTerminalsOrPlugins"
    "WriteToStdin"
    "WebAccess"
    "ReadCliPipes"
    "MessageAndLaunchOtherPlugins"
    "Reconfigure"
    "FullHdAccess"
    "StartWebServer"
    "InterceptInput"
    "ReadPaneContents"
    "RunActionsAsUser"
    "WriteToClipboard"
    "ReadSessionEnvironmentVariables"
  ];
  permissionsFile = pkgs.writeText "zellij-permissions.kdl" (
    ''
      "${config.xdg.configHome}/zellij/plugins/zjstatus.wasm" {
    ''
    + lib.concatMapStringsSep "\n" (permission: "    ${permission}") zjstatusPermissions
    + "\n}\n"
  );
in
{
  programs.zellij = {
    enable = true;
    package = lib.mkIf isKronii zellijKronii;

    # No auto-start and no web UI: zellij is a command, not a service.
    enableBashIntegration = false;
    enableZshIntegration = false;
    enableFishIntegration = false;

    settings = {
      # Stylix installs the base16 palette over zellij's default theme.
      theme = "default";
      default_mode = "normal";

      # Match the tmux setup: mouse on, vi keys in scroll/search, and the
      # system clipboard through OSC 52 so copy works over ssh too.
      mouse_mode = true;
      copy_clipboard = "system";
      copy_on_select = true;
      scroll_buffer_size = 10000;
      scrollback_editor = "nvim";

      web_server = false;
      web_sharing = "disabled";
      show_release_notes = false;
    }
    // lib.optionalAttrs isKronii {
      default_layout = "kronii";
      pane_frames = true;
      # Managed below instead of programs.zellij.plugins: that option also
      # adds the status bar as a background plugin, causing a second instance
      # and a duplicate permission prompt on first launch.
      plugins.zjstatus._props.location = "file:${config.xdg.configHome}/zellij/plugins/zjstatus.wasm";
    };

    layouts = lib.optionalAttrs isKronii {
      kronii = ''
                layout {
                  default_tab_template {
                    children
                    pane size=1 borderless=true {
                      plugin location="zjstatus" {
        ${zjstatusConfig "KRONII"}
                      }
                    }
                  }
                }
      '';

      # The ssh greeter (hosts/kronii/ssh.nix runs `zellij --layout welcome`).
      # Same kronii zjstatus bar as the normal layout; the session-manager
      # plugin is the greeter itself, with its banner rebranded by
      # pkgs/zellij-kronii.
      welcome = ''
                layout {
                  default_tab_template {
                    children
                    pane size=1 borderless=true {
                      plugin location="zjstatus" {
        ${zjstatusConfig "HELLO FROM KRONII"}
                      }
                    }
                  }
                  tab {
                    pane borderless=true {
                      plugin location="welcome-screen"
                    }
                  }
                }
                session_serialization false
      '';
    };

    # Vim habits zellij does not bind by default. The rest of the vi keys
    # (hjkl, d/u, Ctrl-f/b) are already in the stock scroll and search modes.
    extraConfig = ''
      keybinds {
        scroll {
          bind "/" { SwitchToMode "EnterSearch"; SearchInput 0; }
          bind "g" { ScrollToTop; }
          bind "G" { ScrollToBottom; }
          bind "q" { SwitchToMode "Normal"; }
        }
        search {
          bind "n" { Search "down"; }
          bind "N" { Search "up"; }
          bind "q" { SwitchToMode "Normal"; }
        }
      }
    '';
  };

  # Stable path, so Zellij keeps the plugin's permissions across rebuilds.
  xdg.configFile = lib.mkIf isKronii {
    "zellij/plugins/zjstatus.wasm".source = pkgs.zellijPlugins.zjstatus;
  };

  # zellij caches plugin permissions in ~/.cache/zellij/permissions.kdl. Seed
  # zjstatus's entry (and replace it on rebuilds) so it never asks. Other
  # plugins' entries are preserved. This has to be a real writable file, not
  # a home.file symlink into the store, because zellij rewrites it.
  home.activation.zellijPluginPermissions = lib.mkIf isKronii (
    lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      perm_file="$HOME/.cache/zellij/permissions.kdl"
      ${pkgs.coreutils}/bin/mkdir -p "$(${pkgs.coreutils}/bin/dirname "$perm_file")"
      ${pkgs.coreutils}/bin/touch "$perm_file"
      ${pkgs.coreutils}/bin/chmod u+w "$perm_file"
      tmp="$(${pkgs.coreutils}/bin/mktemp)"
      ${pkgs.gawk}/bin/awk '
        /^[^[:space:]].*\{/ && index($0, "zjstatus.wasm") { skip = 1 }
        skip { if ($0 ~ /^}/) skip = 0; next }
        { print }
      ' "$perm_file" > "$tmp"
      printf '\n' >> "$tmp"
      ${pkgs.coreutils}/bin/cat ${permissionsFile} >> "$tmp"
      ${pkgs.coreutils}/bin/cat "$tmp" > "$perm_file"
      ${pkgs.coreutils}/bin/rm -f "$tmp"
    ''
  );
}
