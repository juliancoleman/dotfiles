# Obsidian's community plugins: which ones, at which version, and that they are switched on.
#
# The vault carries its plugins with it (`.obsidian/plugins` travels by Syncthing like the notes), so every
# device already gets the same files. What that does not give: a fixed version, a check that the code is
# what the author published, and a list of switched-on plugins that survives two Obsidians writing it at
# once. On 2026-11-28 exactly that happened: the calendar was switched on on one computer, the other wrote
# its older list, Syncthing kept one, and the calendar was off everywhere until 2026-12-14.
#
# So at each rebuild the plugins below are put into the vault at their pinned versions (copied, not linked:
# the phone has no /nix/store), and every id in `enabled` is added to the vault's list. Settings
# (`data.json`) are the plugin's own and are left alone. A plugin updated from inside Obsidian goes back to
# its pin at the next rebuild: to update one, change the tag and hashes here.
#
#   nix store prefetch-file https://github.com/<repo>/releases/download/<tag>/main.js
#
# Our own plugins (Cairn, id `cairn-tracker`, ~/code/cairn) have no home on a server yet. Until they do, they
# reach the vault by `bun run deploy` in their repository and the other devices by Syncthing, and are only
# switched on here. Once they are hosted, each becomes an entry of its own here, fetched at a commit.
{ lib, pkgs, ... }:
let
  release = { id, repo, tag, main, manifest, styles }:
    let
      get = file: hash: pkgs.fetchurl {
        url = "https://github.com/${repo}/releases/download/${tag}/${file}";
        inherit hash;
      };
    in
    pkgs.runCommand "obsidian-plugin-${id}-${tag}" { } ''
      mkdir -p $out
      cp ${get "manifest.json" manifest} $out/manifest.json
      cp ${get "styles.css" styles} $out/styles.css
      # Obsidian's installer ends the code with this line. With it the files here are byte for byte what an
      # install from inside the app leaves (compared 2026-12-14 for all three below).
      { cat ${get "main.js" main}; printf '\n/* nosourcemap */'; } > $out/main.js
    '';

  pinned = [
    {
      id = "full-calendar-remastered";
      repo = "obsidian-full-calendar-remastered/plugin-full-calendar";
      tag = "0.13.7";
      main = "sha256-KQnYsYaBnWhYNsuMbMOu8L8JJhnRSP7SbGWylCGwTAY=";
      manifest = "sha256-3ngqK69CuQ1cC32t8NpLketGZi0dUssE2+1pZ+dLxsc=";
      styles = "sha256-uQTMYPbJj3pz661HcyeVAcy7FHxiguZgIe2exM8i7/A=";
    }
    {
      id = "person-network";
      repo = "oxilldat/obsidian-person-network";
      tag = "1.3.7";
      main = "sha256-iQX9YKUUEHkEKshh/b/hKQalzqo/6G6w9QrnQxhVRvY=";
      manifest = "sha256-NC7T3I0naww0AsE1oseRdIfiUrnYt5qUaNWOPm6WXvI=";
      styles = "sha256-5O2tj9OwSVgAK5ftzCZh27vCECllM0AUhJ3X1kTPgoA=";
    }
    {
      id = "vcf-contacts";
      repo = "broekema41/obsidian-vcf-contacts";
      tag = "2.4.2";
      main = "sha256-tuzoyGcrpHZ8HMkU+MK9ksmnX1FaoDfFdIQN1qfdZFg=";
      manifest = "sha256-U2gdwJEJl01CBjOiCtIxfzTnrHnXZDmWyoHIC0nL9Mc=";
      styles = "sha256-Poy8IVv8SUaOzy6wLmAN7UCy+49evMAhfXunrAr+VCc=";
    }
  ];

  enabled = map (plugin: plugin.id) pinned ++ [ "cairn-tracker" ];
  # Plugins that are gone: taken off the list so that Obsidian does not look for them. `board` was the
  # tracker's first form, for a day; `tracker` its id until it was named Cairn (2026-12-14).
  retired = [ "board" "tracker" ];

  sync = pkgs.writeShellApplication {
    name = "obsidian-plugins-sync";
    runtimeInputs = with pkgs; [ coreutils diffutils jq ];
    text = ''
      config="$HOME/obsidian-vault/.obsidian"
      # A machine whose vault has not arrived yet has nothing to put them in.
      [ -d "$config" ] || exit 0
      ${lib.concatMapStrings (plugin: ''
        for file in main.js manifest.json styles.css; do
          cmp -s "${release plugin}/$file" "$config/plugins/${plugin.id}/$file" \
            || install -D -m 644 "${release plugin}/$file" "$config/plugins/${plugin.id}/$file"
        done
      '') pinned}
      # Only write when something is missing or retired: a plugin switched on by hand stays, and an
      # unchanged list gives Syncthing nothing to argue about.
      list="$config/community-plugins.json"
      [ -s "$list" ] || printf '[]' > "$list"
      want=${lib.escapeShellArg (builtins.toJSON enabled)}
      retired=${lib.escapeShellArg (builtins.toJSON retired)}
      if ! jq -e --argjson want "$want" --argjson retired "$retired" '($want - .) == [] and (. - $retired) == .' "$list" > /dev/null; then
        jq --argjson want "$want" --argjson retired "$retired" '(. - $retired) as $kept | $kept + ($want - $kept)' "$list" > "$list.new"
        mv "$list.new" "$list"
      fi
    '';
  };
in
{
  home.activation.obsidianPlugins = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    ${sync}/bin/obsidian-plugins-sync
  '';
}
