# syntax=docker/dockerfile:1

FROM ghcr.io/cirruslabs/flutter:3.44.0 AS cli-builder

USER root
ENV PUB_CACHE=/var/cache/pub-cache
WORKDIR /workspace

COPY ariami_core/pubspec.* /workspace/ariami_core/
COPY ariami_cli/pubspec.* /workspace/ariami_cli/
WORKDIR /workspace/ariami_cli
RUN --mount=type=cache,target=/var/cache/pub-cache \
    flutter pub get

COPY ariami_core/ /workspace/ariami_core/
COPY ariami_cli/ /workspace/ariami_cli/
RUN --mount=type=cache,target=/var/cache/pub-cache \
    flutter pub get --offline \
    && dart build cli -o build/cli-out

FROM ghcr.io/cirruslabs/flutter:3.44.0 AS web-assets

USER root
ENV PUB_CACHE=/var/cache/pub-cache
WORKDIR /workspace

COPY ariami_core/pubspec.* /workspace/ariami_core/
COPY ariami_cli/pubspec.* /workspace/ariami_cli/
COPY ariami_web/pubspec.* /workspace/ariami_web/
RUN --mount=type=cache,target=/var/cache/pub-cache \
    cd /workspace/ariami_cli && flutter pub get \
    && cd /workspace/ariami_web && flutter pub get

COPY ariami_core/ /workspace/ariami_core/
COPY ariami_cli/ /workspace/ariami_cli/
COPY ariami_web/ /workspace/ariami_web/
RUN --mount=type=cache,target=/var/cache/pub-cache \
    cd /workspace/ariami_cli && flutter pub get --offline && flutter build web -t lib/web/main.dart \
    && cd /workspace/ariami_web && flutter pub get --offline && flutter build web --release --base-href /play/ \
    && mkdir -p /web /web_player \
    && cp -R /workspace/ariami_cli/build/web/. /web/ \
    && cp -R /workspace/ariami_web/build/web/. /web_player/

FROM rust:1-bookworm AS sonic-builder

ARG TARGETARCH
COPY sonic/ /workspace/sonic/
WORKDIR /workspace/sonic
RUN --mount=type=cache,id=cargo-registry,target=/usr/local/cargo/registry \
    --mount=type=cache,id=cargo-git,target=/usr/local/cargo/git \
    --mount=type=cache,id=sonic-target-${TARGETARCH},target=/workspace/sonic/target \
    cargo build --release --features aac-fdk --lib \
    && mkdir -p /out \
    && cp target/release/libsonic_transcoder.so /out/libsonic_transcoder.so

FROM debian:bookworm-slim AS runtime

RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates curl ffmpeg \
    && rm -rf /var/lib/apt/lists/*

RUN mkdir -p /opt/ariami/bin /opt/ariami/lib /opt/ariami/web /opt/ariami/web_player /data /music

COPY --from=cli-builder /workspace/ariami_cli/build/cli-out/bundle/bin/ariami_cli /opt/ariami/bin/ariami_cli
COPY --from=cli-builder /workspace/ariami_cli/build/cli-out/bundle/lib/ /opt/ariami/lib/
COPY --from=sonic-builder /out/libsonic_transcoder.so /opt/ariami/lib/libsonic_transcoder.so
COPY --from=web-assets /web/ /opt/ariami/web/
COPY --from=web-assets /web_player/ /opt/ariami/web_player/
COPY --from=cli-builder /workspace/ariami_cli/ariami_cli-launcher.sh /opt/ariami/ariami_cli
COPY --from=cli-builder /workspace/ariami_cli/SETUP.txt /opt/ariami/SETUP.txt
COPY --from=cli-builder /workspace/ariami_cli/HEADLESS.md /opt/ariami/HEADLESS.md

RUN chmod +x /opt/ariami/ariami_cli /opt/ariami/bin/ariami_cli

# Run as an unprivileged user: only /data (config, auth stores, caches) needs
# to be writable; the application binaries and the /music library stay
# read-only. Host-mounted volumes must be readable (and /data writable) by
# uid 10001 — see DOCKER.md.
RUN useradd --system --uid 10001 --home-dir /data --shell /usr/sbin/nologin ariami \
    && chown -R ariami:ariami /data

ENV ARIAMI_DATA_DIR=/data
ENV ARIAMI_CONTAINER=1

VOLUME ["/data", "/music"]
# Default container port. A bridge-mode ARIAMI_PORT override needs a matching
# container-side published port, for example ARIAMI_PORT=2000 with 2000:2000.
EXPOSE 8080
WORKDIR /opt/ariami
USER ariami

HEALTHCHECK --interval=30s --timeout=5s --start-period=30s --retries=3 \
    CMD curl -fsS "http://127.0.0.1:${ARIAMI_PORT:-8080}/api/ping" || exit 1

ENTRYPOINT ["/opt/ariami/bin/ariami_cli"]
CMD ["--server-mode"]
