
set -Ee
set -x

IMAGE_NAME="mynginx"
IMAGE_TAG="1.0"
CONTAINER_NAME="customnginx"
REGISTRY_CONTAINER="registrynginx"
WORK_DIR="docker-custom-image"

# Check Docker
docker --version

# Create working directory and enter it
mkdir -p "$WORK_DIR"
cd "$WORK_DIR"

# Create Dockerfile
cat > Dockerfile <<'DOCKERFILE'
FROM nginx:latest
COPY index.html /usr/share/nginx/html/index.html
EXPOSE 80
DOCKERFILE

# Create the web page
cat > index.html <<'HTML'
<!DOCTYPE html>
<html>
<head>
    <title>My Custom Docker Image</title>
</head>
<body>
    <h1>Hello from My Custom Docker Image!</h1>
    <p>This web page is running inside an Nginx Docker container.</p>
</body>
</html>
HTML

# Build and verify the custom image
docker build -t "${IMAGE_NAME}:${IMAGE_TAG}" .
docker images

# Remove a previous container with this name, if one exists
docker rm -f "$CONTAINER_NAME" 2>/dev/null || true

# Run the custom image
docker run -d --name "$CONTAINER_NAME" -p 8080:80 "${IMAGE_NAME}:${IMAGE_TAG}"
docker ps

echo "Test the custom web page at: http://localhost:8080"
read -r -p "Press Enter after testing the page to stop the container..."

# Stop and verify the container
docker stop "$CONTAINER_NAME"
docker ps -a

# Docker Hub is optional for the local build/run part.
read -r -p "Do you have a Docker Hub account and want to do the registry steps? (y/n): " DO_REGISTRY

if [[ "$DO_REGISTRY" =~ ^[Yy]$ ]]; then
    read -r -p "Enter your Docker Hub username: " DOCKER_USERNAME

    if [[ -z "$DOCKER_USERNAME" ]]; then
        echo "No username entered. Skipping Docker Hub steps."
    else
        # Sign in interactively; Docker prompts for credentials.
        docker login

        # Tag and push the image to Docker Hub
        docker tag "${IMAGE_NAME}:${IMAGE_TAG}" \
            "${DOCKER_USERNAME}/${IMAGE_NAME}:${IMAGE_TAG}"
        docker push "${DOCKER_USERNAME}/${IMAGE_NAME}:${IMAGE_TAG}"

        # Pull the image back from Docker Hub
        docker pull "${DOCKER_USERNAME}/${IMAGE_NAME}:${IMAGE_TAG}"

        # Run the image pulled from the registry
        docker rm -f "$REGISTRY_CONTAINER" 2>/dev/null || true
        docker run -d --name "$REGISTRY_CONTAINER" -p 8081:80 \
            "${DOCKER_USERNAME}/${IMAGE_NAME}:${IMAGE_TAG}"
        docker ps

        echo "Test the registry image at: http://localhost:8081"
    fi
else
    echo "Skipping Docker Hub login, tag, push and pull."
    echo "The local Dockerfile, image build and container test are complete."
fi

set +x
echo "Experiment 4 script completed."    <h1>Hello from My Custom Docker Image!</h1>
    <p>This web page is running inside an Nginx Docker container.</p>
</body>
</html>
EOF

# Build custom Docker image
docker build -t mynginx:1.0 .

# Verify image
docker images

# Remove an old container with the same name, if present
docker rm -f customnginx 2>/dev/null || true

# Run custom image
docker run -d --name customnginx -p 8080:80 mynginx:1.0

# Check running container
docker ps

echo "Open http://localhost:8080 in your browser"

# Stop container
docker stop customnginx

# Verify stopped container
docker ps -a

# Login to Docker Hub
docker login

# Tag image for Docker Hub
docker tag mynginx:1.0 "$DOCKER_USERNAME/mynginx:1.0"

# Push image
docker push "$DOCKER_USERNAME/mynginx:1.0"

# Pull image from Docker Hub
docker pull "$DOCKER_USERNAME/mynginx:1.0"

# Remove old registry container if present
docker rm -f registrynginx 2>/dev/null || true

# Run image pulled from Docker Hub
docker run -d --name registrynginx -p 8081:80 "$DOCKER_USERNAME/mynginx:1.0"

# Verify container
docker ps

echo "Open http://localhost:8081 in your browser"

echo "Experiment 4 completed successfully!"
