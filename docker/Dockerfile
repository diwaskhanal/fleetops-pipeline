# FleetOps image: official Odoo 19 plus the FleetOps addon and its settings.
# The digest fixes the exact base image. Dependabot proposes newer ones.
FROM odoo:20.0-20261215@sha256:6db78f0b6876775dca62bd693b847e589b0c6b9c49ff5dea3a805c0f614d0655

ARG ADDON_PATH=custom_addons/fleetops
ARG ADDON_REVISION=unknown

LABEL org.opencontainers.image.title="FleetOps" \
      org.opencontainers.image.revision="${ADDON_REVISION}"

# Not /mnt/extra-addons: the official image declares that path as a volume, so
# Docker can keep serving the old code from it after an upgrade.
# Files stay owned by root: the running app cannot change its own code.
COPY .source/fleetops/${ADDON_PATH} /opt/fleetops/addons/fleetops
COPY config/odoo/odoo.conf /etc/odoo/odoo.conf
COPY --chmod=0755 docker/entrypoint.sh /usr/local/bin/fleetops-entrypoint

# Same non-root user as the official image, stated here so it cannot change
# without us noticing.
USER odoo

HEALTHCHECK --interval=30s --timeout=10s --start-period=90s --retries=3 \
    CMD ["curl", "-fsS", "-o", "/dev/null", "http://127.0.0.1:8069/web/health"]

ENTRYPOINT ["fleetops-entrypoint"]
CMD ["odoo"]
