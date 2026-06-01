# ora2pg migration toolbox
# Base: Oracle Linux 8 slim + Oracle Instant Client 21 + DBD::Oracle + Ora2Pg
#
# Repo investigation findings:
#   - oracle-instantclient-release-el8 builds OCI-specific URLs (broken outside OCI)
#   - Public repo: https://yum.oracle.com/repo/OracleLinux/OL8/oracle/instantclient21/x86_64/
#   - Actual package names: oracle-instantclient-basic (no version suffix in name)

FROM oraclelinux:8-slim

# ── Oracle Instant Client 21 ──────────────────────────────────────
RUN printf '[ol8_oracle_instantclient21]\n\
name=Oracle Instant Client 21 for Oracle Linux 8\n\
baseurl=https://yum.oracle.com/repo/OracleLinux/OL8/oracle/instantclient21/x86_64/\n\
gpgcheck=0\n\
enabled=1\n' > /etc/yum.repos.d/oracle-ic.repo && \
    microdnf install -y \
        libaio \
        oracle-instantclient-basic \
        oracle-instantclient-devel \
        oracle-instantclient-sqlplus \
    && microdnf clean all

ENV ORACLE_HOME=/usr/lib/oracle/21/client64
ENV LD_LIBRARY_PATH=/usr/lib/oracle/21/client64/lib
ENV PATH=$PATH:/usr/lib/oracle/21/client64/bin

# ── Build tools + PostgreSQL client ──────────────────────────────
RUN microdnf install -y \
        perl \
        perl-DBI \
        make \
        gcc \
        gzip \
        tar \
        libpq-devel \
        postgresql \
        curl \
    && microdnf clean all

# ── cpanminus ─────────────────────────────────────────────────────
RUN curl -fsSL https://cpanmin.us | perl - App::cpanminus

# ── DBD::Oracle (links against Instant Client SDK headers) ────────
RUN ORACLE_HOME=${ORACLE_HOME} cpanm --notest DBD::Oracle

# ── DBD::Pg ───────────────────────────────────────────────────────
RUN cpanm --notest DBD::Pg

# ── Ora2Pg from GitHub (not indexed in cpandb) ────────────────────
ARG ORA2PG_VERSION=24.3
RUN curl -sL "https://github.com/darold/ora2pg/archive/refs/tags/v${ORA2PG_VERSION}.tar.gz" \
        | tar xz -C /tmp && \
    cd /tmp/ora2pg-${ORA2PG_VERSION} && \
    perl Makefile.PL && make && make install && \
    cd / && rm -rf /tmp/ora2pg-*

RUN mkdir -p /etc/ora2pg /output /migration
WORKDIR /migration
CMD ["tail", "-f", "/dev/null"]
