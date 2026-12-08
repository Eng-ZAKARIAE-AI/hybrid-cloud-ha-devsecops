# Intentionally outdated base image and dependency, used only to demonstrate the Trivy gate.
# Use an outdated Python image as the base for the deliberately vulnerable demo.
FROM python:3.8-slim-buster
# Install old package versions so the Trivy demonstration has findings to report.
RUN pip install --no-cache-dir "requests==2.19.0" "pyyaml==5.3"
# Run the demo image as the unprivileged nobody UID.
USER 65534
