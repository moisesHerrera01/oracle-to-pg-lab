# ora2pg migration toolbox
# Base: Debian Bookworm + Oracle Instant Client (Basic Lite) + DBD::Oracle + Ora2Pg
#
# Oracle Instant Client is downloaded from Oracle's public CDN.
# If the download fails due to Oracle URL changes, download manually:
#   https://www.oracle.com/database/technologies/instant-client/linux-x86-64-downloads.html
# and COPY the zip files into the build context before building.

FROM debian:bookworm-slim

ARG IC_VERSION=21.13.0.0.0dbru
ARG IC_BASE_URL=https://download.oracle.com/otn_software/linux/instantclient/2113000

RUN apt-get update && apt-get install -y --no-install-recommends \
        perl \
        make \
        gcc \
        libaio1 \
        wget \
        unzip \
        cpanminus \
        libdbd-pg-perl \
        libpq-dev \
        postgresql-client \
    && rm -rf /var/lib/apt/lists/*

# Download and install Oracle Instant Client (Basic Lite + SDK)
RUN wget -q -O /tmp/ic-basic.zip \
        "${IC_BASE_URL}/instantclient-basiclite-linux.x64-${IC_VERSION}.zip" \
    && wget -q -O /tmp/ic-sdk.zip \
        "${IC_BASE_URL}/instantclient-sdk-linux.x64-${IC_VERSION}.zip" \
    && mkdir -p /opt/oracle \
    && unzip -q /tmp/ic-basic.zip -d /opt/oracle \
    && unzip -q /tmp/ic-sdk.zip   -d /opt/oracle \
    && rm /tmp/ic-basic.zip /tmp/ic-sdk.zip \
    && find /opt/oracle -maxdepth 1 -name "instantclient_*" \
         -exec sh -c 'echo "$1" > /etc/ld.so.conf.d/oracle-ic.conf' _ {} \; \
    && ldconfig

# Resolve ORACLE_HOME from the unpacked directory name
ENV ORACLE_HOME_BASE=/opt/oracle
RUN IC_DIR=$(ls -d /opt/oracle/instantclient_* | head -1) && \
    echo "ORACLE_HOME=${IC_DIR}" >> /etc/environment && \
    echo "LD_LIBRARY_PATH=${IC_DIR}" >> /etc/environment

# Set build-time env for cpan install step
ENV LD_LIBRARY_PATH=/opt/oracle/instantclient_21_13
ENV ORACLE_HOME=/opt/oracle/instantclient_21_13

# Install DBD::Oracle (links against Instant Client SDK)
RUN ORACLE_HOME=${ORACLE_HOME} cpanm --notest DBD::Oracle

# Install Ora2Pg and its Perl dependencies
RUN cpanm --notest Ora2Pg

RUN mkdir -p /etc/ora2pg /output /migration
WORKDIR /migration
CMD ["tail", "-f", "/dev/null"]
