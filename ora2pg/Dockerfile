# ora2pg migration toolbox
# Base: Oracle Linux 8 slim — has Oracle yum repos pre-configured,
# so Oracle Instant Client installs via microdnf without external downloads.

FROM oraclelinux:8-slim

# ── Oracle Instant Client 21 via Oracle's own yum repo ───────────
# oracle-instantclient-release-el8 enables the IC repository on OL8.
# No wget / zip extraction needed — packages come straight from Oracle's repo.
RUN microdnf install -y oracle-instantclient-release-el8 && \
    microdnf install -y \
        oracle-instantclient21-basic \
        oracle-instantclient21-devel \
        oracle-instantclient21-sqlplus \
    && microdnf clean all

ENV ORACLE_HOME=/usr/lib/oracle/21/client64
ENV LD_LIBRARY_PATH=/usr/lib/oracle/21/client64/lib
ENV PATH=$PATH:/usr/lib/oracle/21/client64/bin

# ── Perl + build tools + PostgreSQL client ────────────────────────
RUN microdnf install -y \
        perl \
        perl-DBI \
        perl-DBD-Pg \
        make \
        gcc \
        libpq-devel \
        postgresql \
        curl \
    && microdnf clean all

# ── cpanminus ─────────────────────────────────────────────────────
RUN curl -fsSL https://cpanmin.us | perl - App::cpanminus

# ── DBD::Oracle (links against Instant Client SDK headers) ────────
RUN ORACLE_HOME=${ORACLE_HOME} cpanm --notest DBD::Oracle

# ── Ora2Pg ────────────────────────────────────────────────────────
RUN cpanm --notest Ora2Pg

RUN mkdir -p /etc/ora2pg /output /migration
WORKDIR /migration
CMD ["tail", "-f", "/dev/null"]
