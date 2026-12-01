#!/bin/bash
set -Eeuo pipefail

W="$HOME/exp10-monitoring"
SCRIPT="$(readlink -f "$0")"

if [[ "${1:-}" == "--cleanup" ]]; then
    kubectl delete hpa,svc cloud-app-monitor --ignore-not-found
    kubectl delete deploy cloud-app-monitor cloud-app-load --ignore-not-found
    echo "Cleanup completed."
    exit 0
fi

echo "[1/8] Checking dependencies..."

if ! command -v apt-get >/dev/null; then
    echo "Ubuntu/Debian required."
    exit 1
fi

if ! command -v curl >/dev/null || ! command -v ca-certificates >/dev/null; then
    sudo apt-get update -qq
    sudo apt-get install -y -qq curl ca-certificates
fi

if ! command -v docker >/dev/null; then
    sudo apt-get update -qq
    sudo apt-get install -y -qq docker.io
fi

sudo systemctl enable --now docker

ARCH=$(uname -m)
[[ "$ARCH" == "x86_64" ]] && ARCH=amd64
[[ "$ARCH" == "aarch64" ]] && ARCH=arm64

if ! command -v kubectl >/dev/null; then
    V=$(curl -fsSL --max-time 10 https://dl.k8s.io/release/stable.txt)
    curl -fsSL --max-time 30 "https://dl.k8s.io/release/$V/bin/linux/$ARCH/kubectl" -o /tmp/kubectl
    sudo install -m 755 /tmp/kubectl /usr/local/bin/kubectl
    rm -f /tmp/kubectl
fi

if ! command -v minikube >/dev/null; then
    curl -fsSL --max-time 30 "https://github.com/kubernetes/minikube/releases/latest/download/minikube-linux-$ARCH" -o /tmp/minikube
    sudo install -m 755 /tmp/minikube /usr/local/bin/minikube
    rm -f /tmp/minikube
fi

echo "[2/8] Checking Docker access..."

if ! docker info >/dev/null 2>&1; then
    if [[ "${1:-}" != "--run" ]] && [[ "$EUID" -ne 0 ]]; then
        sudo usermod -aG docker "$USER"
        echo "Activating Docker group..."
        sg docker -c "$(printf '%q' "$SCRIPT") --run"
        exit $?
    fi
    echo "Docker is not accessible."
    exit 1
fi

mkdir -p "$W"

echo "[3/8] Starting Minikube..."

minikube status >/dev/null 2>&1 || minikube start --driver=docker --cpus=2 --memory=2500 --wait-timeout=90s

kubectl wait --for=condition=Ready nodes --all --timeout=60s

echo "[4/8] Enabling Metrics Server..."

minikube addons enable metrics-server

cat > "$W/app.yaml" <<'YAML'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: cloud-app-monitor
spec:
  replicas: 2
  selector:
    matchLabels:
      app: cloud-app-monitor
  template:
    metadata:
      labels:
        app: cloud-app-monitor
    spec:
      containers:
      - name: nginx
        image: nginx:1.27
        ports:
        - containerPort: 80
        resources:
          requests:
            cpu: 100m
            memory: 64Mi
          limits:
            cpu: 200m
            memory: 128Mi
---
apiVersion: v1
kind: Service
metadata:
  name: cloud-app-monitor
spec:
  selector:
    app: cloud-app-monitor
  ports:
  - port: 80
    targetPort: 80
YAML

echo "[5/8] Deploying application..."

kubectl apply -f "$W/app.yaml"
kubectl rollout status deployment/cloud-app-monitor --timeout=60s

echo "[6/8] Configuring HPA..."

kubectl autoscale deployment cloud-app-monitor --cpu-percent=60 --min=2 --max=5

echo "Waiting for CPU metrics..."

for i in {1..10}; do
    kubectl top nodes >/dev/null 2>&1 && break
    sleep 3
done

kubectl top nodes || true
kubectl top pods -l app=cloud-app-monitor || true
kubectl get hpa

echo "[7/8] Generating CPU load..."

kubectl run cloud-app-load \
    --image=busybox:1.36 \
    --restart=Never \
    -- /bin/sh -c 'while true; do wget -q -O- http://cloud-app-monitor >/dev/null; done' || true

for i in {1..12}; do
    echo "Monitoring $i/12"
    kubectl get hpa
    kubectl get pods -l app=cloud-app-monitor
    sleep 5
done

echo "[8/8] Final verification..."

kubectl delete pod cloud-app-load --ignore-not-found

kubectl top pods -l app=cloud-app-monitor || true
kubectl get hpa,deployments,pods,services -o wide

kubectl describe hpa cloud-app-monitor > "$W/hpa-description.txt"

echo
echo "EXPERIMENT 10 COMPLETED"
echo "HPA report: $W/hpa-description.txt"
echo "Cleanup: bash exp10.sh --cleanup"
