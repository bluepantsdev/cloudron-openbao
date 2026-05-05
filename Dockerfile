FROM cloudron/base:4.2.0

ARG OPENBAO_VERSION=2.5.3

# Install OpenBao binary
RUN apt-get update && apt-get install -y curl jq && rm -rf /var/lib/apt/lists/* \
    && curl -fsSL https://github.com/openbao/openbao/releases/download/v${OPENBAO_VERSION}/openbao_${OPENBAO_VERSION}_linux_amd64.deb \
       -o /tmp/openbao.deb \
    && dpkg -i /tmp/openbao.deb \
    && rm /tmp/openbao.deb

# Create directories
RUN mkdir -p /app/data/raft /app/data/config /etc/openbao

# Copy config template and start script
COPY openbao.hcl.tmpl /etc/openbao/openbao.hcl.tmpl
COPY start.sh /start.sh
RUN chmod +x /start.sh

EXPOSE 8200 8201

CMD ["/start.sh"]
