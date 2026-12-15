FROM debian:13.7

# The accounts of a server with least privilege:
# - `app` runs the app and owns its logs. It has no login.
# - `engineer` is the human operator, with full sudo.
# - `agent` reads the logs and the journal through its groups, and has no sudo.
# - `deploy` is the account of the pipeline. It may run only deploy-app with sudo.
RUN apt-get update && \
    apt-get install --no-install-recommends -y \
      ca-certificates \
      curl \
      dbus \
      init \
      openssh-server \
      procps \
      sudo && \
    rm -rf /var/lib/apt/lists/* && \
    useradd --system --user-group --no-create-home --shell /usr/sbin/nologin app && \
    install -d -m 2750 -o app -g app /var/log/app && \
    useradd -m -s /bin/bash engineer && \
    echo 'engineer ALL=(ALL) NOPASSWD:ALL' >/etc/sudoers.d/engineer && \
    chmod 440 /etc/sudoers.d/engineer && \
    useradd -m -s /bin/bash -G app,systemd-journal agent && \
    useradd -m -s /bin/bash deploy && \
    echo 'deploy ALL=(root) NOPASSWD: /usr/local/sbin/deploy-app' >/etc/sudoers.d/deploy && \
    chmod 440 /etc/sudoers.d/deploy && \
    rm -f /etc/ssh/ssh_host_* && \
    systemctl enable ssh

# The keys and the CA arrive at runtime from the mounted /pg folder.
COPY pg-setup.sh /usr/local/sbin/pg-setup.sh
COPY pg-setup.service /etc/systemd/system/pg-setup.service
COPY deploy-app /usr/local/sbin/deploy-app
COPY spellbook.service /etc/systemd/system/spellbook.service
RUN chmod 755 /usr/local/sbin/pg-setup.sh /usr/local/sbin/deploy-app && \
    systemctl enable pg-setup

CMD ["/sbin/init"]
