# The app's window in a browser. A graphics card is not needed: Mesa draws on the processor.
FROM debian:trixie-slim AS source
RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates clang curl git libc6-dev libfontconfig-dev libfreetype-dev libharfbuzz-dev \
    libwayland-dev libxcb-randr0-dev libxcb1-dev libxkbcommon-dev lld unzip
ARG TARGETARCH
WORKDIR /tools
RUN set -eu; \
    case "$TARGETARCH" in \
      arm64) \
        blood=linux-arm64 blood_sum=5dfb7513c951b806aa32caf6c2bfedefd07e509571634624f5f27062ad219870 \
        wgpu=linux-aarch64 wgpu_sum=015fcdf1dbae82e614a783cc38017e5399ae0927a889fe9b69c9b664bc61b47a ;; \
      amd64) \
        blood=linux-x86_64 blood_sum=48d8559540831112ae35d5699db990eec5176566eee8e3ac29505fd34e62c1e6 \
        wgpu=linux-x86_64 wgpu_sum=95a4d90c071005a98d03eab348beaa6b07e16eb00d1dcdb9f8348f75eb97ec5a ;; \
      *) echo "no Blood compiler for $TARGETARCH"; exit 1 ;; \
    esac; \
    curl -fsSLo blood.tar.gz "https://github.com/anomalyco/blood/releases/download/v0.0.26/blood-0.0.26-$blood.tar.gz"; \
    curl -fsSLo wgpu.zip "https://github.com/gfx-rs/wgpu-native/releases/download/v29.0.1.1/wgpu-$wgpu-release.zip"; \
    printf '%s  %s\n' "$blood_sum" blood.tar.gz "$wgpu_sum" wgpu.zip | sha256sum -c; \
    mkdir blood wgpu; tar xzf blood.tar.gz -C blood; unzip -q wgpu.zip -d wgpu; \
    cp -r wgpu/include/webgpu /usr/local/include/; cp wgpu/lib/libwgpu_native.so /usr/local/lib/; \
    rm blood.tar.gz wgpu.zip
ENV PATH="/tools/blood:$PATH"
WORKDIR /src
COPY package.blood package.lock ./
COPY src src
COPY demo demo

FROM source AS test
RUN blood check && blood lint && blood test

FROM source AS build
RUN blood build monitor.main --release -o app

FROM debian:trixie-slim
RUN apt-get update && apt-get install -y --no-install-recommends \
      ca-certificates curl fonts-inter libfontconfig1 libfreetype6 libharfbuzz0b libwayland-client0 \
      libxcb-randr0 libxcb1 libxkbcommon0 matchbox-window-manager mesa-vulkan-drivers novnc \
      tigervnc-standalone-server tigervnc-tools websockify xkb-data \
    && rm -rf /var/lib/apt/lists/* \
    && useradd --create-home app
COPY --from=build /usr/local/lib/libwgpu_native.so /usr/local/lib/
WORKDIR /app
COPY --from=build /src/app ./
COPY docker/start.sh ./
COPY docker/fonts.conf /etc/fonts/local.conf
COPY demo demo
RUN mkdir -p /tmp/.X11-unix && chmod 1777 /tmp/.X11-unix && ldconfig
USER app
EXPOSE 6080
ENTRYPOINT ["./start.sh"]
