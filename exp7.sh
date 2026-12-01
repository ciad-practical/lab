#!/usr/bin/env bash
# Experiment 7: Containerize a Spring Boot cloud-native application using Docker.
# Run: chmod +x exp7.sh && ./exp7.sh
# Optional cleanup: ./exp7.sh --cleanup

set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
WORK_DIR="$SCRIPT_DIR/exp7-docker"
PROJECT="$WORK_DIR/cloudapp"
IMAGE_NAME="java-cloud-app"
CONTAINER_NAME="java-cloud-container"
HOST_PORT="${HOST_PORT:-8080}"
APP_PORT=8080
LOG_FILE="$WORK_DIR/container.log"

cleanup_requested=false
if [[ "${1:-}" == "--cleanup" ]]; then
    cleanup_requested=true
elif [[ $# -gt 0 ]]; then
    echo "Usage: $0 [--cleanup]"
    exit 1
fi

echo "========== EXPERIMENT 7 =========="
echo "Containerize a Spring Boot application and deploy it using Docker"
echo

for tool in java mvn curl unzip docker; do
    command -v "$tool" >/dev/null 2>&1 || {
        echo "ERROR: Required command '$tool' is not installed."
        echo "Install JDK 17+, Maven, curl, unzip and Docker, then run this script again."
        exit 1
    }
done

java -version
mvn -version
docker --version
docker info >/dev/null 2>&1 || {
    echo "ERROR: Docker Engine is not running or the current user cannot access Docker."
    echo "Start Docker Desktop/Docker Engine and try again."
    exit 1
}

if [[ "$cleanup_requested" == true ]]; then
    echo "Removing Experiment 7 container and image..."
    docker rm -f "$CONTAINER_NAME" >/dev/null 2>&1 || true
    docker rmi "$IMAGE_NAME" >/dev/null 2>&1 || true
    echo "Cleanup completed."
    exit 0
fi

if [[ "$HOST_PORT" != "8080" ]]; then
    echo "Using host port $HOST_PORT mapped to container port $APP_PORT."
fi

if command -v ss >/dev/null 2>&1 && ss -ltnH | awk '{print $4}' | grep -Eq "(:|\])${HOST_PORT}$"; then
    echo "ERROR: Host port $HOST_PORT is already in use."
    echo "Stop the application using that port, or run:"
    echo "HOST_PORT=8081 $0"
    exit 1
fi

mkdir -p "$PROJECT"
rm -f "$WORK_DIR/project.zip"

echo
echo "[1/10] Creating Spring Boot project..."
curl -fsSL "https://start.spring.io/starter.zip?type=maven-project&language=java&groupId=com.example&artifactId=cloudapp&name=cloudapp&packageName=com.example.cloudapp&packaging=jar&javaVersion=17&dependencies=web" -o "$WORK_DIR/project.zip"
unzip -oq "$WORK_DIR/project.zip" -d "$PROJECT"
rm -f "$WORK_DIR/project.zip"

[[ -f "$PROJECT/pom.xml" ]] || {
    echo "ERROR: Spring Initializr project could not be created."
    exit 1
}

echo
echo "[2/10] Creating Hello REST Controller..."
mkdir -p "$PROJECT/src/main/java/com/example/cloudapp"
cat > "$PROJECT/src/main/java/com/example/cloudapp/HelloController.java" <<'JAVA'
package com.example.cloudapp;

import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RestController;

@RestController
public class HelloController {
    @GetMapping("/hello")
    public String hello() {
        return "Hello! Java Cloud-Native Application is Running in Docker.";
    }
}
JAVA

echo
echo "[3/10] Running Spring Boot application locally for verification..."
(
    cd "$PROJECT"
    mvn -q spring-boot:run
) > "$WORK_DIR/local-app.log" 2>&1 &
LOCAL_PID=$!

local_ready=0
for attempt in $(seq 1 60); do
    if curl -fsS "http://localhost:${APP_PORT}/hello" > "$WORK_DIR/local-response.txt" 2>/dev/null; then
        local_ready=1
        break
    fi
    if ! kill -0 "$LOCAL_PID" 2>/dev/null; then
        break
    fi
    sleep 2
done

if [[ "$local_ready" -ne 1 ]]; then
    kill "$LOCAL_PID" 2>/dev/null || true
    wait "$LOCAL_PID" 2>/dev/null || true
    echo "ERROR: Local Spring Boot application failed to start."
    tail -n 60 "$WORK_DIR/local-app.log" || true
    exit 1
fi

cat "$WORK_DIR/local-response.txt"
kill "$LOCAL_PID" 2>/dev/null || true
pkill -P "$LOCAL_PID" 2>/dev/null || true
wait "$LOCAL_PID" 2>/dev/null || true

echo
echo "[4/10] Packaging Spring Boot application..."
(
    cd "$PROJECT"
    mvn -q clean package -DskipTests
)

JAR_FILE="$(find "$PROJECT/target" -maxdepth 1 -type f -name '*.jar' ! -name '*-sources.jar' ! -name '*-javadoc.jar' | head -n 1)"
[[ -n "$JAR_FILE" ]] || {
    echo "ERROR: Executable JAR was not generated."
    exit 1
}
echo "JAR created: $JAR_FILE"

echo
echo "[5/10] Creating Dockerfile..."
cat > "$PROJECT/Dockerfile" <<'DOCKER'
FROM eclipse-temurin:17-jre
WORKDIR /app
COPY target/*.jar app.jar
EXPOSE 8080
ENTRYPOINT ["java", "-jar", "app.jar"]
DOCKER
cat "$PROJECT/Dockerfile"

echo
echo "[6/10] Building Docker image..."
docker rm -f "$CONTAINER_NAME" >/dev/null 2>&1 || true
docker build -t "$IMAGE_NAME" "$PROJECT"

echo
echo "[7/10] Verifying Docker image..."
docker images "$IMAGE_NAME"

echo
echo "[8/10] Running Docker container..."
docker run -d -p "${HOST_PORT}:${APP_PORT}" --name "$CONTAINER_NAME" "$IMAGE_NAME"

echo
echo "[9/10] Verifying container and REST API..."
ready=0
for attempt in $(seq 1 60); do
    if curl -fsS "http://localhost:${HOST_PORT}/hello" > "$WORK_DIR/container-response.txt" 2>/dev/null; then
        ready=1
        break
    fi
    container_state="$(docker inspect -f '{{.State.Status}}' "$CONTAINER_NAME" 2>/dev/null || true)"
    if [[ "$container_state" != "running" ]]; then
        break
    fi
    sleep 2
done

if [[ "$ready" -ne 1 ]]; then
    echo "ERROR: Containerized application did not respond."
    docker logs "$CONTAINER_NAME" || true
    exit 1
fi

docker ps --filter "name=^/${CONTAINER_NAME}$"
echo "API response:"
cat "$WORK_DIR/container-response.txt"

echo
echo "[10/10] Demonstrating Docker container lifecycle..."
echo "--- Container logs ---"
docker logs "$CONTAINER_NAME" 2>&1 | tee "$LOG_FILE"

echo "--- Stop container ---"
docker stop "$CONTAINER_NAME"
docker ps -a --filter "name=^/${CONTAINER_NAME}$"

echo "--- Start container again ---"
docker start "$CONTAINER_NAME"
sleep 3
curl -fsS "http://localhost:${HOST_PORT}/hello"
echo

echo "--- Restart container ---"
docker restart "$CONTAINER_NAME"
sleep 3
curl -fsS "http://localhost:${HOST_PORT}/hello"
echo

echo
echo "========== EXPERIMENT 7 COMPLETED =========="
echo "Docker image:       $IMAGE_NAME"
echo "Container:          $CONTAINER_NAME"
echo "Application URL:    http://localhost:${HOST_PORT}/hello"
echo "Project directory:  $PROJECT"
echo "Container logs:     $LOG_FILE"
echo
echo "The container and image are retained for inspection and screenshots."
echo "To stop the container:  docker stop $CONTAINER_NAME"
echo "To start it again:       docker start $CONTAINER_NAME"
echo "To remove container and image: ./$(basename "$0") --cleanup"
if [[ "$HOST_PORT" != "8080" ]]; then
    echo "Note: Host port $HOST_PORT was used because port 8080 was unavailable."
fi
