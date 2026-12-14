FROM debian:bookworm-slim

ARG AGY_VERSION
ARG AGY_DOWNLOAD_URL
ARG AGY_SHA512
ARG AGY_UID=1000
ARG AGY_GID=100

ENV DEBIAN_FRONTEND=noninteractive \
    TZ=Asia/Shanghai \
    LANG=en_US.UTF-8 \
    LC_ALL=en_US.UTF-8 \
    TERM=xterm-256color \
    AGY_CLI_DISABLE_AUTO_UPDATE=true \
    DBUS_SESSION_BUS_ADDRESS=unix:path=/tmp/agy-dbus/bus

RUN apt-get update && apt-get install -y --no-install-recommends \
      ca-certificates \
      curl \
      git \
      jq \
      less \
      locales \
      openssh-client \
      procps \
      python3 \
      python3-venv \
      tmux \
      tzdata \
      vim-tiny \
      dbus \
      gnome-keyring \
      libsecret-1-0 \
      libsecret-tools \
    && sed -i 's/^# *en_US.UTF-8 UTF-8/en_US.UTF-8 UTF-8/' /etc/locale.gen \
    && locale-gen \
    && ln -snf "/usr/share/zoneinfo/${TZ}" /etc/localtime \
    && echo "${TZ}" > /etc/timezone \
    && rm -rf /var/lib/apt/lists/*

# Install and verify official Antigravity CLI binary
RUN set -eu; \
    test -n "${AGY_DOWNLOAD_URL}" && test -n "${AGY_SHA512}"; \
    mkdir -p /tmp/agy-stage; \
    case "${AGY_DOWNLOAD_URL}" in \
      *.tar.gz*) \
        curl -fsSL -o /tmp/agy-stage/agy.tar.gz "${AGY_DOWNLOAD_URL}"; \
        echo "${AGY_SHA512}  /tmp/agy-stage/agy.tar.gz" | sha512sum -c -; \
        tar -xzf /tmp/agy-stage/agy.tar.gz -C /tmp/agy-stage antigravity; \
        install -m 0755 /tmp/agy-stage/antigravity /usr/local/bin/agy; \
        ;; \
      *) \
        curl -fsSL -o /tmp/agy-stage/agy "${AGY_DOWNLOAD_URL}"; \
        echo "${AGY_SHA512}  /tmp/agy-stage/agy" | sha512sum -c -; \
        install -m 0755 /tmp/agy-stage/agy /usr/local/bin/agy; \
        ;; \
    esac; \
    rm -rf /tmp/agy-stage; \
    /usr/local/bin/agy --version

# Align container user with nasdd doudou (UID 1000, GID 100)
RUN set -eu; \
    if ! getent group "${AGY_GID}" >/dev/null; then \
      groupadd -g "${AGY_GID}" agygroup; \
    fi; \
    useradd -m -u "${AGY_UID}" -g "${AGY_GID}" -s /bin/bash agy; \
    mkdir -p /workspace /home/agy/.gemini /home/agy/.local/share/keyrings /home/agy/.config /tmp/agy-dbus; \
    chown -R "${AGY_UID}:${AGY_GID}" /workspace /home/agy /tmp/agy-dbus; \
    chmod 0700 /home/agy/.local/share/keyrings /tmp/agy-dbus

# Ensure interactive shells (docker exec) inherit shared D-Bus and UTF-8 settings
RUN printf '%s\n' \
      'export DBUS_SESSION_BUS_ADDRESS=unix:path=/tmp/agy-dbus/bus' \
      'export AGY_CLI_DISABLE_AUTO_UPDATE=true' \
      'export TERM=xterm-256color' \
      'export LANG=en_US.UTF-8' \
      'export LC_ALL=en_US.UTF-8' \
      > /etc/profile.d/agy-env.sh \
    && chmod 0644 /etc/profile.d/agy-env.sh

COPY --chmod=0755 entrypoint.sh /usr/local/bin/entrypoint.sh

LABEL org.opencontainers.image.title="antigravity-nasdd" \
      org.opencontainers.image.description="Containerized Google Antigravity CLI with headless keyring & Remote Control supervision for QNAP nasdd" \
      org.opencontainers.image.version="${AGY_VERSION}"

USER agy
WORKDIR /workspace

HEALTHCHECK --interval=30s --timeout=10s --start-period=20s --retries=3 \
  CMD test -S /tmp/agy-dbus/bus && /usr/local/bin/agy --version >/dev/null 2>&1

ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
