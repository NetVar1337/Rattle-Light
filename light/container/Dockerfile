# syntax=docker/dockerfile:1
# Minimal Rattle-Light runtime: no Bazel, no Rust toolchain, no proof tooling.
# Build from a packaged core distribution directory:
#   docker build -f light/container/Dockerfile --build-arg DIST=dist -t rattle-light .
FROM scratch
ARG DIST=dist
COPY ${DIST}/bin/rattle-light /usr/local/bin/rattle-light
COPY ${DIST}/bin/rattle-light-build /usr/local/bin/rattle-light-build
COPY ${DIST}/bin/rattle-light-core /usr/local/bin/rattle-light-core
COPY ${DIST}/lib/rattle-light/x86_64-linux /usr/local/lib/rattle-light/x86_64-linux
COPY ${DIST}/VERSION ${DIST}/ENGINE ${DIST}/SOURCE_COMMIT ${DIST}/SOURCE_COMPILER /usr/local/
COPY ${DIST}/LICENSE ${DIST}/NOTICE /usr/local/share/
ENV RATTLE_LIGHT_HOME=/usr/local
ENV PATH=/usr/local/bin
ENTRYPOINT ["/usr/local/bin/rattle-light"]
CMD ["doctor"]
