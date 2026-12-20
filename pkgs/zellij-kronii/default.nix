# zellij with kronii's welcome-screen branding. The session-manager plugin
# is embedded in the zellij binary, so the banner is patched in place; the
# replacement strings are the same byte length, keeping the wasm blob valid.
{
  lib,
  python3,
  runCommand,
  zellij,
  zellij-unwrapped,
}:

let
  patchedUnwrapped =
    runCommand "zellij-unwrapped-kronii-${zellij-unwrapped.version}"
      {
        nativeBuildInputs = [ python3 ];
        inherit (zellij-unwrapped) version meta;
      }
      ''
        cp -r ${zellij-unwrapped} $out
        chmod -R u+w $out
        python3 ${./patch.py} $out/bin/zellij
      '';
in
# The zellij wrapper only symlinks the unwrapped package, so overriding its
# input keeps the shell completions and metadata intact.
zellij.override { zellij-unwrapped = patchedUnwrapped; }
