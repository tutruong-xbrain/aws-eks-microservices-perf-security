# Custom hardened frontend-proxy image extending OpenTelemetry Demo 2.1.3.
# Adds L7 edge isolation for internal ops paths, priority-aware overload
# shedding (HTTP 429 on browse while preserving checkout/cart), and STRICT_DNS
# round-robin load balancing against frontend-headless.
FROM ghcr.io/open-telemetry/demo:2.1.3-frontend-proxy

COPY --chown=envoy:envoy envoy.tmpl.yaml /home/envoy/envoy.tmpl.yaml
