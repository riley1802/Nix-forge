# GitHub from this computer

You can read GitHub but you cannot push to it, and `gh pr create` will be
refused. Do not ask Riley for a token. To open a pull request:

1. Work in `/projects/Nix-forge` or `/projects/Cassini`.
2. Commit on a branch whose name starts with `agent/`.
3. Create the file `/projects/.pr-requests/<short-name>.md` in one step:

   ```
   Nix-forge
   agent/<branch>
   The pull request's title
   The body: what changed, why, and how you checked it.
   ```

4. Wait 20 seconds, then read `/projects/.pr-requests/<short-name>.result`. It
   holds the pull request's address, or why it was refused.

To add commits to the same pull request, commit and write the request again.
Changes under `.github`, `.githooks`, `secrets` or `tools`, and to `flake.nix`
or `flake.lock`, are not published: they are posted as an issue for Riley to
read. Give him the issue's address from the answer. Nothing
you ask for is ever merged; Riley does that.
