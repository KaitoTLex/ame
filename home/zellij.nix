# zellij, themed by stylix and keyed like vim. This lives in the shared home
# config so a session on any ame host reads the same theme and keys, whether
# it started locally or over ssh.
{ ... }:
{
  programs.zellij = {
    enable = true;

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
}
