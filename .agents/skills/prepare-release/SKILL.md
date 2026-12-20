---
name: prepare-release
description: Prepare, package or publish a DarkStar beta or full version. Use only when the user asks to make or continue a beta or release.
disable-model-invocation: true
---

# Prepare a release

docs/releases.md is the procedure. Follow it in order, and stop for the user's approval where this says so.

1. Agree the version. Suggest the next one from config/version and gh release list. The first test of a version is beta.1.
2. List what players will notice since the last release from git log and the changelog. Write it in plain words, with known issues. Show it to the user.
3. Do the prepare step. Every check must pass. Never skip, weaken or rerun one until it happens to pass.
4. Ask before merging or pushing to master.
5. Ask before starting release.yml. Follow it with gh run watch and report any failed job with its cause.
6. Package from exactly the commit of the draft. Ask before uploading, because it sends the package to GitHub.
7. Give the user the draft link and the list to play through. Wait until they say it passed on another PC.
8. Ask before starting publish.yml. Then give them the link, and update the status in docs/releases.md.
