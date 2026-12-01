# tmux with vi keybindings, shared by every account and host in ame.
{
  programs.tmux = {
    enable = true;
    terminal = "tmux-256color";

    # Match the editor: vi keys in copy mode, status prompts and for panes.
    keyMode = "vi";
    customPaneNavigationAndResize = true;
    mouse = true;

    # Esc in insert mode is a reflex; don't let tmux sit on it waiting for a
    # chord.
    escapeTime = 10;

    extraConfig = ''
      # Copy-mode yanks go to the terminal's clipboard (OSC 52).
      set -g set-clipboard on
    '';
  };
}
