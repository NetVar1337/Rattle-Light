# Setup Rattle-Light

Installs Rattle-Light from a GitHub release into a CI job and adds it to `PATH`.

```yaml
- uses: NetVar1337/Rattle-Light/.github/actions/setup-rattle-light@v0.1.0
  with:
    version: 0.1.0
    components: stdlib-o3   # optional; defaults are launcher, compiler-light, stdlib-dev
- run: rattle-light build src/main.rt -o app
- run: ./app
```

The action downloads `components.tsv` and `SHA256SUMS` from the release, then invokes
`light/scripts/install.sh`, which verifies every archive against the manifest before extraction.

Use `prefix` to control the install location. Outputs `prefix`, `rattle-light`, and
`rattle-light-core` are available to later steps.