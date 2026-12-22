# Rattle-Light container

A `scratch` image containing only the launcher, the lightweight compiler, and the dev standard
library. It has no shell, package manager, Bazel, Rust toolchain, or proof tooling.

```sh
light/scripts/package.sh \
    --light-core /path/to/rattle_light_core \
    --library /path/to/stdlib \
    --core-only --output dist

docker build -f light/container/Dockerfile --build-arg DIST=dist -t rattle-light .
docker run --rm -v "$PWD:/work" -w /work rattle-light build src/main.rt -o app
```

The image runs unproved builds only. The full compiler and proof tooling are intentionally absent.
