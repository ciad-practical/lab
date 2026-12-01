#!/bin/bash
set -Eeuo pipefail

GREEN='\033[0;32m'
RED='\033[0;31m'
YELLOW='\033[1;33m'
NC='\033[0m'

PROJECT="$HOME/exp12-product-service/product-service"
IMAGE="product-service:latest"
API_KEY="${API_KEY:-cloud123}"
HOST_PORT="${HOST_PORT:-}"
PF_PID="$HOME/.exp12-port-forward.pid"
PF_LOG="$HOME/.exp12-port-forward.log"

info(){ echo -e "${GREEN}[INFO]${NC} $1"; }
warn(){ echo -e "${YELLOW}[WARNING]${NC} $1"; }
error(){ echo -e "${RED}[ERROR]${NC} $1"; exit 1; }

cleanup(){
    echo "Cleaning Experiment 12..."
    kubectl delete deployment product-service --ignore-not-found=true >/dev/null 2>&1 || true
    kubectl delete service product-service --ignore-not-found=true >/dev/null 2>&1 || true
    if [ -f "$PF_PID" ]; then
        kill "$(cat "$PF_PID")" >/dev/null 2>&1 || true
        rm -f "$PF_PID"
    fi
    docker rmi "$IMAGE" >/dev/null 2>&1 || true
    minikube image rm "$IMAGE" >/dev/null 2>&1 || true
    echo "Cleanup completed."
}

if [[ "${1:-}" == "--cleanup" ]]; then
    cleanup
    exit 0
fi

command -v sudo >/dev/null 2>&1 || error "sudo is required."

info "Checking dependencies..."

MISSING=()
for p in curl unzip maven openjdk-17-jdk docker.io iproute2; do
    dpkg -s "$p" >/dev/null 2>&1 || MISSING+=("$p")
done

if [ ${#MISSING[@]} -gt 0 ]; then
    info "Installing missing packages: ${MISSING[*]}"
    sudo apt-get update -qq
    sudo apt-get install -y "${MISSING[@]}"
fi

if ! command -v kubectl >/dev/null 2>&1; then
    info "Installing kubectl..."
    ARCH=$(dpkg --print-architecture)
    case "$ARCH" in
        amd64) KARCH="amd64" ;;
        arm64) KARCH="arm64" ;;
        *) error "Unsupported architecture: $ARCH" ;;
    esac
    KVER=$(curl -fsSL https://dl.k8s.io/release/stable.txt)
    curl -fsSL "https://dl.k8s.io/release/${KVER}/bin/linux/${KARCH}/kubectl" -o /tmp/kubectl
    sudo install -m 0755 /tmp/kubectl /usr/local/bin/kubectl
fi

if ! command -v minikube >/dev/null 2>&1; then
    info "Installing Minikube..."
    ARCH=$(dpkg --print-architecture)
    case "$ARCH" in
        amd64) MARCH="amd64" ;;
        arm64) MARCH="arm64" ;;
        *) error "Unsupported architecture: $ARCH" ;;
    esac
    curl -fsSL "https://storage.googleapis.com/minikube/releases/latest/minikube-linux-${MARCH}" -o /tmp/minikube
    sudo install -m 0755 /tmp/minikube /usr/local/bin/minikube
fi

info "Checking Java and Maven..."
java -version
mvn -version

info "Starting Docker..."
sudo systemctl enable --now docker

if ! docker info >/dev/null 2>&1; then
    sudo usermod -aG docker "$USER"
    error "Docker permission missing. Log out and log in again, then run this script."
fi

info "Checking Minikube..."
if ! minikube status -f '{{.Host}}' 2>/dev/null | grep -q '^Running$'; then
    minikube start --driver=docker --cpus=2 --memory=2500 --wait=all --wait-timeout=180s
fi

kubectl config use-context minikube >/dev/null
kubectl wait --for=condition=Ready nodes --all --timeout=120s

info "Preparing Spring Boot project..."
mkdir -p "$(dirname "$PROJECT")"

if [ ! -f "$PROJECT/pom.xml" ]; then
    mkdir -p "$PROJECT"
    curl -fsSL "https://start.spring.io/starter.zip?type=maven-project&language=java&packaging=jar&javaVersion=17&groupId=com.example&artifactId=product-service&name=ProductServiceApplication&packageName=com.example.productservice&dependencies=web" -o /tmp/product-service.zip
    unzip -oq /tmp/product-service.zip -d "$PROJECT"
fi

cd "$PROJECT"

mkdir -p src/main/java/com/example/productservice
mkdir -p src/main/resources

cat > src/main/java/com/example/productservice/ProductServiceApplication.java <<'EOF'
package com.example.productservice;

import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;

@SpringBootApplication
public class ProductServiceApplication {
    public static void main(String[] args) {
        SpringApplication.run(ProductServiceApplication.class, args);
    }
}
EOF

cat > src/main/java/com/example/productservice/ProductController.java <<'EOF'
package com.example.productservice;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RestController;

@RestController
public class ProductController {

    @Value("${app.api-key}")
    private String expectedApiKey;

    @GetMapping("/product")
    public ResponseEntity<String> getProduct(
            @RequestHeader(value = "API-Key", required = false) String apiKey) {

        if (apiKey == null || !apiKey.equals(expectedApiKey)) {
            return ResponseEntity.status(HttpStatus.UNAUTHORIZED)
                    .body("Unauthorized");
        }

        return ResponseEntity.ok("Product Service is Running");
    }
}
EOF

cat > src/main/resources/application.properties <<'EOF'
server.port=8080
app.api-key=${API_KEY:cloud123}
EOF

cat > Dockerfile <<'EOF'
FROM eclipse-temurin:17-jre
WORKDIR /app
COPY target/*.jar app.jar
EXPOSE 8080
ENTRYPOINT ["java", "-jar", "app.jar"]
EOF

info "Building Spring Boot application..."
mvn -B -q clean package -DskipTests

info "Building Docker image..."
docker build -t "$IMAGE" .

info "Loading image into Minikube..."
minikube image load "$IMAGE"

info "Deploying application to Kubernetes..."

kubectl apply -f - <<EOF
apiVersion: apps/v1
kind: Deployment
metadata:
  name: product-service
spec:
  replicas: 1
  selector:
    matchLabels:
      app: product-service
  template:
    metadata:
      labels:
        app: product-service
    spec:
      containers:
        - name: product-service
          image: product-service:latest
          imagePullPolicy: Never
          ports:
            - containerPort: 8080
          env:
            - name: API_KEY
              value: "$API_KEY"
          startupProbe:
            tcpSocket:
              port: 8080
            periodSeconds: 2
            failureThreshold: 30
          readinessProbe:
            tcpSocket:
              port: 8080
            periodSeconds: 2
            failureThreshold: 15
          livenessProbe:
            tcpSocket:
              port: 8080
            periodSeconds: 10
            failureThreshold: 3
---
apiVersion: v1
kind: Service
metadata:
  name: product-service
spec:
  type: NodePort
  selector:
    app: product-service
  ports:
    - port: 8080
      targetPort: 8080
      protocol: TCP
EOF

info "Waiting for application readiness..."
kubectl rollout status deployment/product-service --timeout=180s
kubectl get pods -l app=product-service
kubectl get service product-service
kubectl get endpoints product-service

info "Selecting host port..."
if [ -z "$HOST_PORT" ]; then
    for p in $(seq 8082 8099); do
        if ! ss -ltnH | grep -qE ":${p}[[:space:]]"; then
            HOST_PORT="$p"
            break
        fi
    done
    [ -n "$HOST_PORT" ] || error "No free port found between 8082 and 8099."
else
    if ss -ltnH | grep -qE ":${HOST_PORT}[[:space:]]"; then
        error "Port $HOST_PORT is already occupied. Set HOST_PORT to another free port."
    fi
fi

info "Starting port forwarding on port $HOST_PORT..."

if [ -f "$PF_PID" ]; then
    kill "$(cat "$PF_PID")" >/dev/null 2>&1 || true
    rm -f "$PF_PID"
fi

nohup kubectl port-forward service/product-service "$HOST_PORT:8080" --address 127.0.0.1 > "$PF_LOG" 2>&1 < /dev/null &
echo $! > "$PF_PID"

READY=0
for i in $(seq 1 40); do
    if ! kill -0 "$(cat "$PF_PID")" 2>/dev/null; then
        break
    fi

    CODE=$(curl -sS -o /tmp/product-response -w '%{http_code}' "http://127.0.0.1:$HOST_PORT/product" 2>/dev/null || true)

    if [ "$CODE" = "401" ] || [ "$CODE" = "200" ]; then
        READY=1
        break
    fi

    sleep 1
done

if [ "$READY" -ne 1 ]; then
    cat "$PF_LOG"
    error "Application did not respond through port forwarding."
fi

info "Testing API without API key..."
CODE=$(curl -sS -o /tmp/product-unauthorized -w '%{http_code}' "http://127.0.0.1:$HOST_PORT/product")

if [ "$CODE" != "401" ]; then
    error "Expected HTTP 401, received HTTP $CODE."
fi

echo "HTTP $CODE: $(cat /tmp/product-unauthorized)"

info "Testing API with valid API key..."
CODE=$(curl -sS -o /tmp/product-authorized -w '%{http_code}' -H "API-Key: $API_KEY" "http://127.0.0.1:$HOST_PORT/product")

if [ "$CODE" != "200" ]; then
    error "Expected HTTP 200, received HTTP $CODE."
fi

echo "HTTP $CODE: $(cat /tmp/product-authorized)"

echo
echo -e "${GREEN}========================================${NC}"
echo -e "${GREEN} EXPERIMENT 12 COMPLETED SUCCESSFULLY${NC}"
echo -e "${GREEN}========================================${NC}"
echo
echo "Application URL: http://127.0.0.1:$HOST_PORT/product"
echo "API Key: $API_KEY"
echo "Without API key: HTTP 401"
echo "With API key: HTTP 200"
echo
echo "Port forwarding is running in the background."
echo "Port-forward log: $PF_LOG"
echo "Stop port forwarding: kill \$(cat $PF_PID)"
echo "Cleanup: bash exp12.sh --cleanup"
