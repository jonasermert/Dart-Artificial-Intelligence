FROM dart:3.14.4-sdk AS compiler
WORKDIR /src
COPY pubspec.yaml pubspec.lock ./
RUN dart pub get --enforce-lockfile
COPY packages/dart_evals/lib/ ./packages/dart_evals/lib/
COPY eval_command.dart agent.dart flutter_ai.dart github_app.dart jobs.dart sessions.dart deployment.dart workflow.dart batch.dart ./
COPY desktop/lib/ ./desktop/lib/
COPY LICENSE NOTICE THIRD_PARTY_LICENSES.md ./
COPY tool/notices.dart ./tool/
RUN dart compile exe -DDAI_CONTAINER=true agent.dart -o /dai && dart tool/notices.dart /notices

FROM debian:trixie-slim AS runtime
ARG TARGETARCH
COPY tool/stage_runtime.sh /stage.sh
COPY tool/runtime_manifest.sh /manifest.sh
RUN apt-get update && apt-get install -y --no-install-recommends libsqlite3-0 ca-certificates libgcc-s1 && \
    sh /stage.sh /rootfs "$TARGETARCH" && sh /manifest.sh /rootfs && chown -R 1000:1000 /rootfs/data

FROM runtime AS source-fetch
COPY tool/runtime_sources.sh /sources.sh
RUN sh /sources.sh

FROM scratch AS runtime-sources
COPY --from=source-fetch /export/ /

FROM scratch
COPY --from=runtime /rootfs/ /
COPY --from=compiler /notices/ /usr/share/doc/dai/
COPY --from=compiler /dai /dai
ENV HOME=/data LD_LIBRARY_PATH=/lib
USER 1000:1000
WORKDIR /data
ENTRYPOINT ["/dai"]
CMD ["--help"]
