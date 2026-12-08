# Start a build stage used to install runtime packages separately.
FROM python:3.13-slim AS build
# Set the working directory for build commands and copied files.
WORKDIR /app
# Copy only the runtime dependency manifest to improve Docker layer caching.
COPY requirements.txt .
# Install runtime packages into a directory that can be copied into the final image.
RUN pip install --no-cache-dir --prefix=/install -r requirements.txt

# Start the smaller runtime stage used to execute the API.
FROM python:3.13-slim
# Apply OS package updates, remove package indexes, uninstall packaging tools,
# and create a dedicated non-root account for the application.
RUN apt-get update \
    && apt-get upgrade -y --no-install-recommends \
    && rm -rf /var/lib/apt/lists/* \
    && pip uninstall -y pip setuptools wheel \
    && useradd --uid 10001 --no-create-home --shell /usr/sbin/nologin app
# Set the runtime working directory.
WORKDIR /app
# Copy the installed runtime packages from the build stage.
COPY --from=build /install /usr/local
# Copy the FastAPI application module into the image.
COPY main.py .
# Run the server as the unprivileged application user.
USER 10001
# Document the port used by the ASGI server.
EXPOSE 8000
# Send Python output directly to the container logs.
ENV PYTHONUNBUFFERED=1
# Start Uvicorn and bind to all container interfaces on port 8000.
CMD ["uvicorn", "main:app", "--host", "0.0.0.0", "--port", "8000"]
