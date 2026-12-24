FROM ubuntu:26.04
ARG HOST_UID=501
RUN apt-get update && apt-get install -y --no-install-recommends \
      build-essential ca-certificates curl fzf git git-delta jq just less openssh-client ripgrep unzip \
    && install -d -m 755 /etc/apt/keyrings \
    && curl -fsSL -o /etc/apt/keyrings/githubcli.gpg https://cli.github.com/packages/githubcli-archive-keyring.gpg \
    && echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/githubcli.gpg] https://cli.github.com/packages stable main" > /etc/apt/sources.list.d/github-cli.list \
    && apt-get update && apt-get install -y --no-install-recommends gh \
    && rm -rf /var/lib/apt/lists/* \
    && useradd -m -u ${HOST_UID} -s /bin/bash dev \
    && echo "alias j='just -f /devbox/justfile'" >> /etc/bash.bashrc
ENV HOME=/home/dev LANG=C.UTF-8 SHELL=/bin/bash PATH=/home/dev/.local/bin:/usr/local/bin:/usr/bin:/bin
# command scope, so a repository's own core.hooksPath cannot turn the push guard off
ENV GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.hooksPath GIT_CONFIG_VALUE_0=/devbox/git-hooks
USER dev
WORKDIR /work/git
